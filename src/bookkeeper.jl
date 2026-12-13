# Bookkeeping shared by the agents (port of agents/bookkeeper.py,
# balance_sheet.py and of the helpers of agents/agents.py and bank.py):
# payments, taxes, deposits and banks, workforce, loans and capital stock.
#
# Every payment moves deposits (`acct.cash`) or the government's account
# and is recorded in the national accounts (`transfer!`), so the stock-flow
# gap of the credit market stays 0.

#################################
### Money
#################################

cash(s::Depositor) = s.acct.cash
cash(g::GovState) = g.cash
add_cash!(s::Depositor, v) = (s.acct.cash += v; nothing)
add_cash!(g::GovState, v) = (g.cash += v; nothing)

"""
    pay_tax!(eco, payer, amount) -> amount paid

`EconomicAgent.pay_tax`: the payer pays taxes to the government (nothing
when the amount is not positive).
"""
function pay_tax!(eco, payer, amount)
    amount <= 0 && return 0.0
    add_cash!(payer, -amount)
    receive_tax!(eco.gov, amount, eco.step)
    transfer!(eco.accounts, :taxes, payer, eco.gov, amount)
    return amount
end

"`Government.receive_tax`: taxes paid in the period"
receive_tax!(g::GovState, amount, step) = (g.cash += amount; record!(g.taxes, amount, step); nothing)

"`EconomicAgent.receive_interest`: interest on deposits paid by the bank in the period"
receive_interest!(s::Depositor, amount, step) = (s.acct.cash += amount; record!(s.interest, amount, step); nothing)

#################################
### Banks: clients and balance sheet
#################################

"`Bank.deposits`: D_b, the cash of the clients"
function deposits(b::BankState)
    d = 0.0
    @inbounds for a in b.clients
        d += a.cash
    end
    return d
end

"`Bank.reserves`: R_b = D_b + CA_b + NW_b - L_b - B_b"
reserves(b::BankState, d=deposits(b)) = d + b.CA_bt + b.NW - b.L_bt - b.B_bt

"`Bank.add_client`"
function add_client!(b::BankState, a::Account)
    push!(b.clients, a)
    a.bank = b.index
    a.slot = length(b.clients)
    return nothing
end

"`Bank.remove_client` (the last client takes the place of the one removed)"
function remove_client!(b::BankState, a::Account)
    i = a.slot
    last = pop!(b.clients)
    if last !== a
        b.clients[i] = last
        last.slot = i
    end
    a.bank = 0
    a.slot = 0
    return nothing
end

"""
`EconomicAgent.select_deposit_bank` (nd-07, step 16): the agent compares
the rate on deposits of its bank with another bank chosen at random and
moves with probability 1 - exp(-eps_d (i_new - i_old) / i_new) when the new
rate is higher.
"""
function select_deposit_bank!(s::Depositor, eco, rng)
    a = s.acct
    banks = eco.banks
    (a.bank == 0 || length(banks) < 2) && return nothing
    bank = banks[a.bank]
    other = banks[rand(rng, 1:length(banks))]
    (other === bank || other.id_bt <= bank.id_bt) && return nothing
    probability = 1 - exp(-eco.p.eps_d * (other.id_bt - bank.id_bt) / other.id_bt)
    if rand(rng) < probability
        remove_client!(bank, a)
        add_client!(other, a)
    end
    return nothing
end

#################################
### Workforce (FirmBookkeeper)
#################################

"`FirmBookkeeper.labor_costs`: wage bill of the workforce"
labor_costs(s) = sum((c.qty * c.price for c in s.workforce); init=0.0)
"`FirmBookkeeper.employed_labor`"
employed_labor(s) = sum((c.qty for c in s.workforce); init=0.0)
"`FirmBookkeeper.average_wage` (NaN without workers)"
function average_wage(s)
    q = employed_labor(s)
    return q <= 0 ? NaN : labor_costs(s) / q
end

"`FirmBookkeeper.add_to_workforce`: a new contract, or joined with the worker's contract"
function add_to_workforce!(s, worker::HHState, qty, price)
    for c in s.workforce
        if c.worker === worker
            total = c.qty + qty
            total > 0 && (c.price = (c.price * c.qty + price * qty) / total)
            c.qty = total
            return nothing
        end
    end
    push!(s.workforce, LaborContract(worker, qty, price))
    return nothing
end

"`FirmBookkeeper.fire`: the contract `i` ends"
function fire!(s, i::Int)
    c = s.workforce[i]
    s.workforce[i] = s.workforce[end]
    pop!(s.workforce)
    lost_job!(c.worker, c.qty)
    return nothing
end

"`FirmBookkeeper.lay_off_labor`: random workers leave until the excess of labor is removed"
function lay_off_labor!(s, excess, rng)
    while excess > 0 && !isempty(s.workforce)
        i = rand(rng, 1:length(s.workforce))
        excess -= s.workforce[i].qty
        fire!(s, i)
    end
end

"`FirmBookkeeper.lay_off_from_turnover`: int(n upsilon) random workers leave"
function lay_off_from_turnover!(s, upsilon, rng)
    n = floor(Int, length(s.workforce) * upsilon)
    for _ in 1:n
        fire!(s, rand(rng, 1:length(s.workforce)))
    end
end

"`FirmBookkeeper.pay_wages`"
function pay_wages!(s, eco)
    for c in s.workforce
        wage = c.qty * c.price
        add_cash!(s, -wage)
        c.worker.acct.cash += wage
        transfer!(eco.accounts, :wages, s, c.worker, wage)
    end
end

#################################
### Loans (CGFirmBookkeeper)
#################################

"`CGFirmBookkeeper.loan_costs`: interest due on the outstanding loans (2.13)"
loan_costs(s::FirmState) = sum((interest_due(l) for l in s.loans); init=0.0)
"`CGFirmBookkeeper.principal_due` (2.22)"
total_principal_due(s::FirmState) = sum((principal_due(l) for l in s.loans); init=0.0)
"`CGFirmBookkeeper.outstanding_loans`"
outstanding_loans(s::FirmState) = sum((l.outstanding for l in s.loans); init=0.0)

"`CGFirmBookkeeper.pay_loans`: interest and principal to the banks (step 12)"
function pay_loans!(s::FirmState, eco)
    s.principal_paid = total_principal_due(s)
    i = 1
    while i <= length(s.loans)
        l = s.loans[i]
        interest = interest_due(l)
        principal = principal_due(l)
        add_cash!(s, -(interest + principal))
        receive_loan_payment!(l.lender, l, interest, principal, eco.step)
        transfer!(eco.accounts, :loan_interest, s, l.lender, interest)
        if is_repaid(l)
            deleteat!(s.loans, i)
        else
            i += 1
        end
    end
end

"`Bank.receive_loan_payment`"
function receive_loan_payment!(b::BankState, l::LoanContract, interest, principal, step)
    l.outstanding -= principal
    b.L_bt -= principal
    b.NW += interest
    record!(b.interest, interest, step)
    return nothing
end

"New loans of the period above the principal repayments (not distributed as dividends)"
net_new_credit(s::FirmState) = max(0.0, s.new_loans - s.principal_paid)

"`choose_banks`: a random sample of banks, the lowest interest rate on loans first"
function choose_banks(banks, sample, rng)
    chosen = sample_without_replacement(rng, banks, min(sample, length(banks)))
    return sort!(chosen; by=b -> b.il_bt)
end

"`Bank.lending_capacity`: loans that keep the capital ratio at the target"
lending_capacity(b::BankState, p) = max(0.0, b.NW / p.cr_target - b.L_bt)

risk_aversion(p, ::CGState) = p.zeta_c
risk_aversion(p, ::KGState) = p.zeta_k

"""
`Bank.request_loan`: the bank grants the largest amount (up to the request
and its lending capacity) with a positive expected return, reducing it by
20% while the return is negative (at most 30 times). Returns the amount.
"""
function request_loan!(b::BankState, firm::FirmState, amount, eco)
    p = eco.p
    amount = min(amount, lending_capacity(b, p))
    ocf = firm.OCF_ct
    zeta = risk_aversion(p, firm)
    accepted = false
    for _ in 1:30
        amount <= 1e-6 && return 0.0
        ds = debt_service(p, b.il_bt, amount)
        pr = default_probability(ocf, ds, zeta)
        if expected_return(p, b.il_bt, amount, pr) > 0
            accepted = true
            break
        end
        amount *= 0.8
    end
    accepted || return 0.0
    loan = LoanContract(b, amount, b.il_bt, p.eta, amount)
    b.L_bt += amount
    b.new_loans += amount
    # the loan creates a deposit of the firm (got_loan)
    push!(firm.loans, loan)
    firm.acct.cash += amount
    firm.new_loans += amount
    return amount
end

"""
`select_lending_bank` of the firms: the firm asks for credit to a sample of
banks (credit_sample), the lowest interest rate first (steps 6-7)
"""
function select_lending_bank!(s::FirmState, demand, eco, rng)
    s.new_loans = 0.0
    (demand <= 0 || isempty(eco.banks)) && return nothing
    remaining = demand
    for b in choose_banks(eco.banks, eco.p.credit_sample, rng)
        remaining -= request_loan!(b, s, remaining, eco)
        remaining <= 1e-9 && break
    end
    return nothing
end

#################################
### Capital stock (vintages)
#################################

capital_quantity(c::CGState) = sum((k.qty for k in c.vintages); init=0.0)
capital_value(c::CGState) = sum((k.qty * k.price for k in c.vintages); init=0.0)
"Value of the capital net of its age: sum k p (1 - age/kappa)"
capital_book_value(c::CGState, kappa) = sum((k.qty * k.price * (1 - k.age / kappa) for k in c.vintages); init=0.0)
"Capital that reaches the end of its life in the next period"
expiring_capital(c::CGState, kappa) = sum((k.qty for k in c.vintages if k.age >= kappa - 1); init=0.0)
"`BalanceSheet.capital_costs`: sum k p / kappa"
capital_costs(c::CGState, kappa) = sum((k.qty * k.price / kappa for k in c.vintages); init=0.0)
capital_costs(::KGState, kappa) = 0.0
remove_expired_capital!(c::CGState, kappa) = filter!(k -> k.age < kappa, c.vintages)
age_capital!(c::CGState) = foreach(k -> k.age += 1, c.vintages)
function average_capital_age(c::CGState)
    q = capital_quantity(c)
    return q <= 0 ? 0.0 : sum((k.qty * k.age for k in c.vintages); init=0.0) / q
end
