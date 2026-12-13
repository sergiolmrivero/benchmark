# Modelo benchmark AB-SFC (Caiani et al., 2016) em ABMEcoSim.jl

[English](README.md) | **Português**

![Julia](https://img.shields.io/badge/julia-%3E%3D1.10-9558B2?logo=julia&logoColor=white)
![Status](https://img.shields.io/badge/status-alpha-orange)

**Bibliotecas:**
[![Ark.jl](https://img.shields.io/badge/Ark.jl-0.5-4063D8?logo=julia&logoColor=white)](https://github.com/ark-ecs/Ark.jl)
[![Distributions.jl](https://img.shields.io/badge/Distributions.jl-0.25-389826?logo=julia&logoColor=white)](https://github.com/JuliaStats/Distributions.jl)
[![JSON.jl](https://img.shields.io/badge/JSON.jl-1-CB3C33?logo=julia&logoColor=white)](https://github.com/JuliaIO/JSON.jl)
[![Parquet2.jl](https://img.shields.io/badge/Parquet2.jl-0.2-50ABF1?logo=apacheparquet&logoColor=white)](https://gitlab.com/ExpandingMan/Parquet2.jl)
[![DataFrames.jl](https://img.shields.io/badge/DataFrames.jl-1.8-9558B2?logo=julia&logoColor=white)](https://github.com/JuliaData/DataFrames.jl)
[![Plots.jl](https://img.shields.io/badge/Plots.jl-1.41-9558B2?logo=julia&logoColor=white)](https://github.com/JuliaPlots/Plots.jl)
[![ABMEcoSim.jl](https://img.shields.io/badge/ABMEcoSim.jl-0.1.0-9558B2?logo=julia&logoColor=white)](../../EcoSim.jl/README.md)

Porte para Julia/Ark.jl do modelo benchmark baseado em agentes e
consistente entre estoques e fluxos de Caiani, Godin, Caverzasi, Gallegati,
Kinsella e Stiglitz (2016), implementado em ABMEcoSim para Python
(`Python/models/benchmark`). Os arquivos `models/model.json` e
`scenarios/scenarios.json` são cópias sem alteração dos originais.

A economia tem 8.000 famílias, 100 firmas de bens de consumo, 20 firmas de
bens de capital, 10 bancos, um governo e um banco central, que se encontram
nos mercados de bens de consumo, bens de capital, trabalho e crédito. O
espaço `National_Accounts` registra todos os pagamentos e monta o balanço
agregado e a matriz de fluxos de transações de cada período. A calibração é
o estado estacionário com crescimento nominal do modelo em Python: as
variáveis reais são constantes e as nominais crescem a gSS = 0,75% por
período.

## Executar

```sh
cd Julia/models/benchmark
julia --project=. -e 'using Pkg; Pkg.instantiate()'       # primeira vez
julia --project=. -t 10 execute_benchmark.jl               # scenarios.json: 10 rodadas x 60 períodos
julia --project=. -t 4 execute_benchmark.jl --runs 4 --steps 100
julia --project=. execute_benchmark.jl --parallel 1 --seed 7
julia --project=. execute_benchmark.jl --set rho=0.8 --set g_ss=0.005   # variáveis do cenário
julia --project=. execute_benchmark.jl --output csv        # CSV em vez de Parquet
```

Os arquivos dos observadores vão para `runs/`: um por tipo de agente e por
espaço, com as mesmas colunas dos arquivos do Python. O script só roda o
modelo; a análise está no notebook e em `src/analysis.jl`.

Testes (estado inicial igual ao do Python, consistência entre estoques e
fluxos, serial = paralelo, regressão):
`julia --project=. -t 3 test/runtests.jl`.

### Notebook

`benchmark.ipynb` é o equivalente do notebook `benchmark.ipynb` do Python.
Ele roda o modelo (`STEPS`, `RUNS` e as mudanças de parâmetros `CHANGES`
são definidos numa célula) e verifica a consistência entre estoques e
fluxos. Mostra as médias de cada tipo de agente e os mercados
(`plot_grid`), o balanço e a matriz de fluxos, e os componentes cíclicos
com suas autocorrelações e correlações cruzadas (Figs. 4–7 do artigo).
Termina com as volatilidades relativas e as séries agregadas com suas taxas
de crescimento. É preciso um kernel do Jupyter para este ambiente,
instalado uma vez com:

```sh
julia --project=. -e 'using IJulia; installkernel("Julia benchmark", "--project=@."; env=Dict("JULIA_NUM_THREADS"=>"10"))'
jupyter lab benchmark.ipynb
```

### Comparação com o modelo em Python

```sh
julia --project=. -t 10 compare/run_sample.jl /algum/dir/jl 30 42     # 30 rodadas, semente 42, fora de runs/
python3 compare/compare_outputs.py --julia /algum/dir/jl --python ../../../Python/models/benchmark/runs
/caminho/do/venv/python compare/initial_state_reference.py           # test/initial_state_python.json
```

`compare_outputs.py` importa os utilitários do modelo em Python. `--julia`
e `--python` aceitam várias pastas, cujas rodadas são reunidas.

## Organização

| Arquivo | Conteúdo | Equivalente em Python |
|---|---|---|
| `src/Benchmark.jl` | Módulo, `BenchmarkParams`, `start_run`, `model_spec()` (tipos de agente, bindings, espaços, sistemas) | `benchmark.py`, `models/model.json` |
| `src/equations.jl` | Equações do modelo (funções puras) | `agents/equations.py`, `agents/model_equations.py` |
| `src/components.jl` | Tags, estados dos agentes, bens, contratos, safras de capital, `snapshot!` | `agents/*.py` (atributos), `goods.py`, `contracts.py` |
| `src/spaces.jl` | Espaços dos mercados e das contas, o recurso `Economy` | `spaces/market.py`, `spaces/accounts.py` |
| `src/accounts.jl` | Balanço, matriz de fluxos, registro dos lançamentos | `spaces/accounts.py`, `spaces/accounting_scheme.py` |
| `src/bookkeeper.jl` | Dinheiro, depósitos, força de trabalho, empréstimos e capital dos agentes | `agents/bookkeeper.py`, `agents/agents.py`, `agents/bank.py` |
| `src/household.jl` | Passo das famílias | `agents/household.py` |
| `src/cgfirm.jl`, `src/kgfirm.jl` | Passos das firmas | `agents/cgfirm.py`, `agents/kgfirm.py` |
| `src/public.jl` | Bancos, governo, banco central | `agents/bank.py`, `agents/government.py` |
| `src/markets.jl` | Pareamento, trocas, estatísticas, alocações iniciais | `spaces/market.py` |
| `src/analysis.jl` | Agregados, filtro HP, FAC/correlações cruzadas, volatilidade relativa, relatório SFC | `utils/stylized_facts.py`, `utils/macro_plots.py` |
| `src/notebook_utils.jl` | Saídas como DataFrames, `plot_grid`, tabelas contábeis, figuras | `utils/benchmark_utils.py` |
| `execute_benchmark.jl` | `run_benchmark` e a linha de comando (sem análise) | `benchmark.py` |
| `compare/` | Amostras de Monte Carlo e a comparação com o Python | — |
| `docs/mapping.md`, `docs/report.md` | Correspondência Python ↔ Julia; relatório do porte (em inglês) | — |

Cada período é um tick de um `EventSchedule`. O sistema `OpenPeriod` abre o
período das contas nacionais. Em seguida, `AgentSteps` executa o passo de
cada agente em ordem aleatória, e os espaços se atualizam em ordem
aleatória (pareamento e estatísticas), como no Python. No Python, cada
agente é observado logo após o seu passo. Aqui cada passo termina com
`snapshot!`, que copia as variáveis observadas que os observadores gravam em
`OnSample`.

O estado de cada agente é uma struct mutável dentro de um componente
imutável (`State{S}`), porque o ABMEcoSim.jl não cria mundos que aceitem
componentes mutáveis. Cada agente tem seu próprio gerador de números
aleatórios (`AgentRNG`), de modo que uma rodada gera os mesmos arquivos em
série e em paralelo.

## Resultados

Julia (60 rodadas, sementes 42 e 7) contra Python (60 rodadas, sementes 42 e
7), 60 períodos. Média sobre rodadas e períodos (taxas por período), com o
escore z da diferença:

| Estatística | Julia | Python | z |
|---|---|---|---|
| PIB real | 33.140 | 33.151 | −0,70 |
| Taxa de desemprego | 6,93% | 6,89% | +1,05 |
| Crescimento do preço dos bens de consumo | 0,645% | 0,643% | +0,39 |
| Crescimento do salário médio | 0,597% | 0,596% | +0,10 |
| Consumo real | 30.869 | 30.877 | −0,52 |
| Investimento real | 2.270 | 2.275 | −0,81 |
| Empréstimos das firmas de consumo / vendas | 1,764 | 1,762 | +0,46 |
| Patrimônio líquido / empréstimos dos bancos | 0,1977 | 0,1965 | +1,78 |
| Taxa de juros dos empréstimos | 0,659% | 0,663% | −1,51 |
| Taxa de juros dos depósitos | 0,282% | 0,285% | −3,66 |
| Volatilidade relativa: investimento | 3,39 | 3,42 | −0,20 |
| Volatilidade relativa: consumo | 0,762 | 0,764 | −0,14 |
| Volatilidade relativa: desemprego | 10,6 | 10,5 | +0,82 |
| corr(produto, desemprego), defasagem 0 | −0,916 | −0,917 | +0,36 |
| máx \|sfc_gap\| | 3,3e-8 | 3,2e-8 | +0,27 |

Das 68 estatísticas comparadas (níveis, razões, taxas, volatilidades,
autocorrelações e correlações cruzadas), 67 diferem em menos de 3 erros
padrão. A exceção é a taxa de juros dos depósitos, cerca de 1% menor em
Julia; ver [docs/report.md](docs/report.md). O balanço inicial sem
heterogeneidade é igual ao do Python até 1e-9. A discrepância entre
estoques e fluxos fica abaixo de 1e-11 dos depósitos.

Tempo para 10 rodadas × 60 períodos, semente 42, em 20 núcleos, com os dois
modelos rodados um depois do outro:

| | Julia | Python |
|---|---|---|
| 10 rodadas, 10 em paralelo | 16,9 s (threads) | 38,2 s (processos) |
| 1 rodada, em série | 11,4 s (≈ 9,5 s de compilação); ≈ 1,9 s por rodada depois de compilado | 19,3 s |
