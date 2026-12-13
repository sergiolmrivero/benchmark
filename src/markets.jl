# Markets (port of spaces/market.py): the matching of the goods and labor
# markets, the updates of the spaces (one per period, in random order after
# the agents) and the initial allocations of labor and credit.

#################################
### Matching (Market.matching, market_type "random")
#################################

"""
    matching!(m, eco, rng)

`Market.matching`: the demands are served one by one, the last one posted
first (Python's `dict.popitem`); each buyer takes offers chosen at random,
at the seller's price, until its demand is met or there are no offers. A
trade can be partial; an offer leaves the market when it is sold out. The
offers not sold are released at the end.
"""
function matching!(m, eco, rng)
    m.market_type == "random" || error("Invalid market matching type $(m.market_type)")
    m.market_demand = sum((demand_good(m, b).qty for b in m.demands); init=0.0)
    m.market_supply = sum((offer_good(m, s).qty for s in m.offers); init=0.0)
    m.traded_qnt = 0.0
    m.traded_value = 0.0
    m.avg_price = 0.0
    offers = m.offers
    while !isempty(m.demands)
        buyer = pop!(m.demands)
        remaining = demand_good(m, buyer).qty
        while remaining > 0 && !isempty(offers)
            i = rand(rng, 1:length(offers))
            seller = offers[i]
            offer = offer_good(m, seller)
            if offer.qty <= 0
                _remove!(offers, i)
                continue
            end
            qty = min(offer.qty, remaining)
            price = offer.price
            remaining -= qty
            m.traded_qnt += qty
            m.traded_value += qty * price
            trade!(m, eco, buyer, seller, qty, price)
            offer.qty = max(offer.qty - qty, 0.0)
            offer.qty <= 0 && _remove!(offers, i)
        end
    end
    m.traded_qnt > 0 && (m.avg_price = m.traded_value / m.traded_qnt)
    empty!(offers)
    return nothing
end

"Removes an offer (the last offer takes its place: the choice is uniform)"
_remove!(v, i) = (v[i] = v[end]; pop!(v); nothing)

offer_good(::LaborMarket, h::HHState) = h.offered_labor
offer_good(::CGMarket, c::CGState) = c.inv_ct
offer_good(::KGMarket, k::KGState) = k.inv_kt
demand_good(::CGMarket, h::HHState) = h.consumption_good
demand_good(::KGMarket, c::CGState) = c.K_demand
demand_good(::LaborMarket, e) = e.labor_demand

#################################
### Trades (Bookkeeper.offer_partially_accepted, got_good, get_accepted_offers)
#################################

"Consumption goods: the household pays the firm and gets the goods"
function trade!(m::CGMarket, eco, h::HHState, c::CGState, qty, price)
    amount = qty * price
    h.acct.cash -= amount
    c.acct.cash += amount
    transfer!(eco.accounts, :consumption, h, c, amount)
    add_consumption_goods!(h, qty, price)
    cg_sold!(c, qty, price)
end

"Capital goods: the CG firm pays the KG firm and gets a new vintage"
function trade!(m::KGMarket, eco, c::CGState, k::KGState, qty, price)
    amount = qty * price
    c.acct.cash -= amount
    k.acct.cash += amount
    transfer!(eco.accounts, :investments, c, k, amount; payer_account=:KA)
    kg_sold!(k, qty, price)
    got_capital!(c, qty, price)
end

"Labor: a contract at the worker's reservation wage (wages are paid in pay_wages)"
function trade!(m::LaborMarket, eco, employer, h::HHState, qty, price)
    got_job!(h, qty, price)
    add_to_workforce!(employer, h, qty, price)
end

#################################
### Updates of the spaces (one per period)
#################################

"`CGMarket.update`: matching, then the dividends are distributed by shares"
function ABMEcoSim.update!(m::CGMarket, sim)
    eco = economy(sim)
    matching!(m, eco, sim.rng)
    m.dividends = m.dividends_pool
    m.dividends_pool = 0.0
    total_shares = sum((h.shares for h in eco.households); init=0.0)
    (m.dividends <= 0 || total_shares <= 0) && return nothing
    for h in eco.households
        receive_dividends!(h, m.dividends * h.shares / total_shares, eco)
    end
    return nothing
end

"""
`KGMarket.update`: matching; the expected price of capital is the average
price of the trades (or of the offers, without trades)
"""
function ABMEcoSim.update!(m::KGMarket, sim)
    eco = economy(sim)
    qty = sum((k.inv_kt.qty for k in m.offers if k.inv_kt.qty > 0); init=0.0)
    offer_price = qty > 0 ? sum((k.inv_kt.price * k.inv_kt.qty for k in m.offers if k.inv_kt.qty > 0); init=0.0) / qty : NaN
    matching!(m, eco, sim.rng)
    if m.traded_qnt > 0
        m.expected_price = m.avg_price
    elseif !isnan(offer_price) && offer_price != 0
        m.expected_price = offer_price
    end
    if m.traded_qnt <= 0 && !isnan(m.expected_price) && m.expected_price != 0
        m.avg_price = m.expected_price
    end
    return nothing
end

"`LaborMarket.update`: matching, then employment, unemployment rate and average wage"
function ABMEcoSim.update!(m::LaborMarket, sim)
    eco = economy(sim)
    matching!(m, eco, sim.rng)
    employment = 0.0
    wages = 0.0
    unemployed = 0
    for h in eco.households
        c = h.labor_contracted
        employment += c.qty
        wages += c.qty * c.price
        c.qty <= 0 && (unemployed += 1)
    end
    n = length(eco.households)
    m.employment = employment
    m.unemployment_rate = n > 0 ? unemployed / n : 0.0
    employment > 0 && (m.avg_wage = wages / employment)
    return nothing
end

"`CreditMarket.update`: statistics of the period and the stock-flow gap"
function ABMEcoSim.update!(m::CreditMarket, sim)
    eco = economy(sim)
    banks = eco.banks
    isempty(banks) && return nothing
    n = length(banks)
    m.avg_il = sum(b.il_bt for b in banks) / n
    m.avg_id = sum(b.id_bt for b in banks) / n
    m.loans = sum(b.L_bt for b in banks)
    m.deposits = sum(deposits(b) for b in banks)
    m.reserves = sum(reserves(b) for b in banks)
    m.bonds_banks = sum(b.B_bt for b in banks)
    m.net_worth_banks = sum(b.NW for b in banks)
    m.bonds_cb = eco.cb.B_CB
    m.cash_advances = sum(eco.cb.cash_advances)
    m.sfc_gap = stock_flow_gap(m, eco)
    return nothing
end

"""
deposits + NW of banks + government account + CB profits not transferred +
dividends in transit - loans - bonds (must be 0)
"""
stock_flow_gap(m::CreditMarket, eco) =
    m.deposits + m.net_worth_banks + eco.gov.cash + eco.cb.profits +
    eco.cg_market.dividends_pool - m.loans - total_bonds(eco.gov)

#################################
### Initial allocations (once a run)
#################################

"""
`LaborMarket.initial_allocation`: the households that start employed are
allocated at random to the employers (CG and KG firms, government) until
their initial labor demand is met. The contract of age a (geometric, with
the turnover upsilon) has the wage of its hiring, wd_ht / (1 + g_ss)^(a+1).
"""
function labor_allocation!(eco, rng)
    employers = Employer[]
    needs = Float64[]
    for e in Iterators.flatten((eco.cgs, eco.kgs, (eco.gov,)))
        if e.Ndc_t > 0
            push!(employers, e)
            push!(needs, e.Ndc_t)
        end
    end
    workers = shuffle(rng, [h for h in eco.households if !h.unemployed])
    for h in workers
        isempty(employers) && break
        i = rand(rng, 1:length(employers))
        e = employers[i]
        qty = min(h.labor_capacity, needs[i])
        price = h.wd_ht * contract_age_factor(eco.p, rng)
        add_to_workforce!(e, h, qty, price)
        got_job!(h, qty, price)
        needs[i] -= qty
        if needs[i] <= 1e-9
            _remove!(employers, i)
            _remove!(needs, i)
        end
    end
    return nothing
end

"""
`contract_age_factor`: (1 + g_ss)^-(a + 1), with the age a of a contract
drawn from the geometric distribution of the turnover
"""
function contract_age_factor(p, rng)
    g, u = p.g_ss, p.upsilon
    (g == 0 || u == 0 || u >= 1) && return 1.0
    age = trunc(Int, log(1.0 - rand(rng)) / log(1.0 - u))
    return (1 + g)^(-(age + 1))
end

"""
`CreditMarket.initial_allocation`: each household and firm deposits its
cash in a bank chosen at random; the initial loans of the firms; the banks
hold reserves lr_target D and bonds with the rest of their funds; the
central bank holds the bonds that match the reserves and the government's
account.
"""
function credit_allocation!(eco, rng)
    banks = eco.banks
    isempty(banks) && return nothing
    for s in Iterators.flatten((eco.households, eco.cgs, eco.kgs))
        add_client!(banks[rand(rng, 1:length(banks))], s.acct)
    end
    for c in eco.cgs
        initial_loans!(c, c.L_ct, eco, rng)
    end
    for k in eco.kgs
        initial_loans!(k, k.L_kt, eco, rng)
    end
    g, cb = eco.gov, eco.cb
    empty!(g.bonds)
    total_reserves = 0.0
    for b in banks
        d = deposits(b)
        b.B_bt = max(0.0, d + b.NW - b.L_bt - eco.p.lr_target * d)
        total_reserves += reserves(b, d)
        b.B_bt > 0 && push!(g.bonds, (b.index, b.B_bt))
    end
    cb.B_CB = total_reserves + g.cash + eco.cg_market.dividends_pool + cb.profits
    cb.B_CB > 0 && push!(g.bonds, (0, cb.B_CB))
    eco.credit.avg_il = sum(b.il_bt for b in banks) / length(banks)
    eco.credit.avg_id = sum(b.id_bt for b in banks) / length(banks)
    return nothing
end

"""
`CreditMarket.initial_loans`: the loans of the steady state with nominal
growth: the loan taken k periods ago (k = 1 ... eta-1) has principal
P / (1 + g_ss)^k, of which k/eta has been repaid; each from a random bank.
"""
function initial_loans!(f::FirmState, stock, eco, rng)
    stock > 0 || return nothing
    eta = eco.p.eta
    growth = 1 + eco.p.g_ss
    new_loan = stock / sum(growth^(-k) * (1 - k / eta) for k in 1:eta-1)
    for k in 1:eta-1
        b = eco.banks[rand(rng, 1:length(eco.banks))]
        principal = new_loan * growth^(-k)
        outstanding = principal * (1 - k / eta)
        push!(f.loans, LoanContract(b, principal, b.il_bt, eta, outstanding))
        b.L_bt += outstanding
    end
    return nothing
end
