# National accounts: aggregate balance sheet and transaction flow matrix
# (port of spaces/accounts.py and spaces/accounting_scheme.py; Caiani et al.,
# 2016, Appendix B, Tables 1 and 2).
#
# Every payment between agents is recorded in the ledger of the period
# (`transfer!`), with the non-monetary flows of the firms (`internal_flow!`)
# and the dividends paid (`dividends!`). The first thing of each period is
# `open_period!` (the system OpenPeriod, before the agents act): it computes
# the balance sheet at the beginning of the period and closes the last
# period (transaction flow matrix). The observer of the space writes, at step
# t, the balance sheet at the beginning of t (bs__*) and the flows of t-1
# (tfm__*).

#################################
### Accounting scheme (accounting_scheme.py)
#################################

"Balance sheet rows and the sectors that hold the stock"
const BS_ROWS = [
    (:deposits, "Deposits", [:hh, :cg, :kg, :bk]),
    (:loans, "Loans", [:cg, :kg, :bk]),
    (:cons_goods, "Cons. goods", [:cg]),
    (:cap_goods, "Cap. goods", [:cg, :kg]),
    (:bonds, "Bonds", [:bk, :gov, :cb]),
    (:reserves, "Reserves", [:bk, :cb]),
    (:advances, "Advances", [:bk, :cb]),
    (:gov_account, "Gov. account at CB", [:gov, :cb]),
]

"Columns of the transaction flow matrix: current (CA) and capital (KA) accounts"
const TFM_COLUMNS = [
    (:hh, "Households", ""), (:cg_ca, "Cons. firms", "CA"), (:cg_ka, "Cons. firms", "KA"),
    (:kg_ca, "Cap. firms", "CA"), (:kg_ka, "Cap. firms", "KA"), (:bk_ca, "Banks", "CA"),
    (:bk_ka, "Banks", "KA"), (:gov, "Govt.", ""), (:cb_ca, "Central bank", "CA"),
    (:cb_ka, "Central bank", "KA"),
]

"Rows of the transaction flow matrix and their columns"
const TFM_ROWS = [
    (:consumption, "Consumption", [:hh, :cg_ca]),
    (:wages, "Wages", [:hh, :cg_ca, :kg_ca, :gov]),
    (:dole, "Dole", [:hh, :gov]),
    (:inventories, "CG on inventories", [:cg_ca, :cg_ka, :kg_ca, :kg_ka]),
    (:investments, "Investments", [:cg_ka, :kg_ca]),
    (:amortization, "Capital amortization", [:cg_ca, :cg_ka]),
    (:taxes, "Taxes", [:hh, :cg_ca, :kg_ca, :bk_ca, :gov]),
    (:dep_interest, "Dep. interest", [:hh, :cg_ca, :kg_ca, :bk_ca]),
    (:bond_interest, "Bonds interest", [:bk_ca, :gov, :cb_ca]),
    (:loan_interest, "Loans interest", [:cg_ca, :kg_ca, :bk_ca]),
    (:adv_interest, "Advances interest", [:bk_ca, :cb_ca]),
    (:profits, "Profits", [:hh, :cg_ca, :cg_ka, :kg_ca, :kg_ka, :bk_ca, :bk_ka]),
    (:cb_profits, "CB profits", [:gov, :cb_ca]),
    (:d_deposits, "Δ Deposits", [:hh, :cg_ka, :kg_ka, :bk_ka]),
    (:d_advances, "Δ Advances", [:bk_ka, :cb_ka]),
    (:d_reserves, "Δ Reserves", [:bk_ka, :cb_ka]),
    (:d_bonds, "Δ Gov. bonds", [:bk_ka, :gov, :cb_ka]),
    (:d_loans, "Δ Loans", [:cg_ka, :kg_ka, :bk_ka]),
    (:d_gov_account, "Δ Gov. account at CB", [:gov, :cb_ka]),
]

const CURRENT_ACCOUNT = Dict(:hh => :hh, :cg => :cg_ca, :kg => :kg_ca, :bk => :bk_ca, :gov => :gov, :cb => :cb_ca)
const CAPITAL_ACCOUNT = Dict(:hh => :hh, :cg => :cg_ka, :kg => :kg_ka, :bk => :bk_ka, :gov => :gov, :cb => :cb_ka)

"Sector of an agent (AGENT_SECTOR)"
sector(::HHState) = :hh
sector(::CGState) = :cg
sector(::KGState) = :kg
sector(::BankState) = :bk
sector(::GovState) = :gov
sector(::CBState) = :cb
sector(::Nothing) = nothing

bs_var(row, sector) = "bs__$(row)__$(sector)"
tfm_var(row, column) = "tfm__$(row)__$(column)"

"Names of the observed variables of the National_Accounts space"
observed_accounts_variables() =
    vcat([bs_var(r, s) for (r, _, ss) in BS_ROWS for s in ss],
         [tfm_var(r, c) for (r, _, cs) in TFM_ROWS for c in cs])

#################################
### Recording the flows
#################################

"""
    transfer!(accounts, row, payer, receiver, amount; payer_account=:CA, receiver_account=:CA)

A payment from `payer` to `receiver` (agent states, or `nothing`) in a row of
the transaction flow matrix: a use (-) of the payer and a source (+) of the
receiver. The money itself is moved by the caller.
"""
function transfer!(a::NationalAccounts, row::Symbol, payer, receiver, amount;
                   payer_account::Symbol=:CA, receiver_account::Symbol=:CA)
    amount == 0 && return nothing
    for (agent, sign, account) in ((payer, -1, payer_account), (receiver, 1, receiver_account))
        s = sector(agent)
        s === nothing && continue
        column = account === :CA ? CURRENT_ACCOUNT[s] : CAPITAL_ACCOUNT[s]
        key = (row, column)
        a.flows[key] = get(a.flows, key, 0.0) + sign * amount
    end
    return nothing
end

"A non-monetary flow of a firm (inventories, amortization): + in its current account, - in its capital account"
function internal_flow!(a::NationalAccounts, row::Symbol, agent, amount)
    amount == 0 && return nothing
    s = sector(agent)
    k1, k2 = (row, CURRENT_ACCOUNT[s]), (row, CAPITAL_ACCOUNT[s])
    a.flows[k1] = get(a.flows, k1, 0.0) + amount
    a.flows[k2] = get(a.flows, k2, 0.0) - amount
    return nothing
end

"Dividends paid by a firm or a bank (received by the households in the profits row)"
dividends!(a::NationalAccounts, payer, amount) =
    (s = sector(payer); a.dividends_paid[s] = get(a.dividends_paid, s, 0.0) + amount; nothing)

#################################
### Periods
#################################

"""
    open_period!(accounts, eco, step)

Opens the period `step` (once): the balance sheet at its beginning, the
transaction flow matrix of the last period and the observed values.
"""
function open_period!(a::NationalAccounts, eco, step::Int)
    a.period >= 0 && step <= a.period && return nothing
    bs = compute_balance_sheet(eco)
    tfm = a.has_balance_sheet ? close_period(a, bs) : Dict{Tuple{Symbol,Symbol},Float64}()
    a.balance_sheet = bs
    a.has_balance_sheet = true
    a.period = step
    empty!(a.flows)
    empty!(a.dividends_paid)
    set_values!(a, bs, tfm)
    return nothing
end

function set_values!(a::NationalAccounts, bs, tfm)
    for (row, _, sectors) in BS_ROWS, s in sectors
        a.values[bs_var(row, s)] = get(bs, (row, s), 0.0)
    end
    for (row, _, columns) in TFM_ROWS, c in columns
        a.values[tfm_var(row, c)] = get(tfm, (row, c), 0.0)
    end
end

"Transaction flow matrix of the period that ends: flows, profits and changes in stocks"
function close_period(a::NationalAccounts, finish)
    start = a.balance_sheet
    tfm = copy(a.flows)
    # profits: balance of the current account; the retained profits go to
    # the capital account; the households receive the dividends
    for s in (:cg, :kg, :bk)
        ca = CURRENT_ACCOUNT[s]
        profits = 0.0
        for ((row, column), v) in a.flows
            column == ca && row != :profits && (profits += v)
        end
        tfm[(:profits, ca)] = -profits
        tfm[(:profits, CAPITAL_ACCOUNT[s])] = profits - get(a.dividends_paid, s, 0.0)
    end
    change(row, s) = get(finish, (row, s), 0.0) - get(start, (row, s), 0.0)
    # an increase of an asset is a use (-), of a liability (negative stock) a source (+)
    stocks = ((:d_deposits, :deposits, (:hh, :cg, :kg, :bk)),
              (:d_loans, :loans, (:cg, :kg, :bk)),
              (:d_bonds, :bonds, (:bk, :gov, :cb)),
              (:d_reserves, :reserves, (:bk, :cb)),
              (:d_advances, :advances, (:bk, :cb)),
              (:d_gov_account, :gov_account, (:gov, :cb)))
    for (tfm_row, bs_row, sectors) in stocks, s in sectors
        tfm[(tfm_row, CAPITAL_ACCOUNT[s])] = -change(bs_row, s)
    end
    return tfm
end

#################################
### Balance sheet
#################################

"Aggregate balance sheet: assets (+) and liabilities (-) of each sector"
function compute_balance_sheet(eco)
    bs = Dict{Tuple{Symbol,Symbol},Float64}()
    add!(key, v) = (bs[key] = get(bs, key, 0.0) + v)
    for h in eco.households
        add!((:deposits, :hh), h.acct.cash)
        add!((:deposits, :bk), -h.acct.cash)
    end
    kappa = eco.p.kappa
    for c in eco.cgs
        add!((:deposits, :cg), c.acct.cash)
        add!((:deposits, :bk), -c.acct.cash)
        add!((:loans, :cg), -outstanding_loans(c))
        add!((:cons_goods, :cg), c.inv_ct.qty * c.uc_ct)
        add!((:cap_goods, :cg), capital_book_value(c, kappa))
    end
    for k in eco.kgs
        add!((:deposits, :kg), k.acct.cash)
        add!((:deposits, :bk), -k.acct.cash)
        add!((:loans, :kg), -outstanding_loans(k))
        add!((:cap_goods, :kg), k.inv_kt.qty * k.uc_kt)
    end
    for b in eco.banks
        add!((:loans, :bk), b.L_bt)
        add!((:bonds, :bk), b.B_bt)
        add!((:reserves, :bk), reserves(b))
        add!((:advances, :bk), -b.CA_bt)
    end
    add!((:bonds, :gov), -total_bonds(eco.gov))
    add!((:gov_account, :gov), eco.gov.cash)
    add!((:bonds, :cb), eco.cb.B_CB)
    add!((:advances, :cb), sum(eco.cb.cash_advances; init=0.0))
    bs[(:reserves, :cb)] = -get(bs, (:reserves, :bk), 0.0)
    bs[(:gov_account, :cb)] = -get(bs, (:gov_account, :gov), 0.0)
    return bs
end
