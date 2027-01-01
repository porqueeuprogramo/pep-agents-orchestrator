# Feature Orchestrator

O **Feature Orchestrator** (`pep-feature-orchestrator`) coordena todo o ciclo de entrega de software para um *issue* do Jira:
- planeamento e implementação;
- revisão de *Pull Requests* e testes *end-to-end*;
- *deploy* automático em produção, quando é seguro.

Funciona com **GitHub Copilot CLI**, **Claude Code**, **OpenAI Codex CLI** e **Gemini CLI**.

Delega cada fase a um agente especialista, acompanha o progresso entre repositórios e pausa sempre que precisa de uma decisão humana ou de uma ação manual.

---

## Agentes e Fases

O orquestrador divide o fluxo de trabalho em **6 fases** e **7 agentes especialistas**:

| Fase | Agente | Responsabilidades e Resultado |
|---|---|---|
| **Planning** | **Feature Planner** (`pep-feature-plan`) | Lê o *issue* no Jira, verifica as *specs* da plataforma e dos serviços nos repositórios e identifica os repositórios afetados. Avalia se cada repositório permite *deploy* automático. Propõe subtarefas para aprovação antes do início do desenvolvimento. |
| **Planning** | **Quality Planner** (`pep-quality-plan`) | Avalia riscos e analisa os critérios de aceitação (ou o comportamento esperado vs. atual, no caso de *bugs*, defeitos e *hotfixes*). Define a estratégia de testes e os cenários de cobertura e de regressão. |
| **Implementation** | **Implementation Agent** (`pep-feature-implement`) | Implementa as alterações aprovadas e escreve os respetivos testes (subtarefas independentes podem correr em paralelo). Lê a *spec* do repositório e, no final de cada implementação, **atualiza-a automaticamente** se as alterações o justificarem. Volta a verificar se o *diff* real continua elegível para *deploy* automático. |
| **Delivery** | **Delivery Agent** (`pep-feature-deliver`) | Executa os testes, valida a qualidade no SonarQube e compara as alterações com o plano de qualidade. Assim que o código é publicado na *branch*, abre os PRs e move o *issue* no Jira para **In Review**. |
| **Automated Review** | **Code Review Agent** (`pep-feature-review`) | Revê os PRs com múltiplos modelos de IA. Para alterações que abrangem vários repositórios, valida também como os PRs se integram entre si. Achados *major* ou críticos disparam até duas rondas de correção e nova revisão antes de parar para intervenção manual. |
| **Human Feedback** | **Review Feedback Agent** (`pep-feature-review-resolve`) | Trata comentários de revisores humanos num PR existente sem reiniciar todo o fluxo de trabalho. |
| **End-to-End Testing** | **E2E Test Agent** (`pep-e2e-runner`) | Quando aplicável, coloca o *issue* em fila para testes E2E em ambiente de teste e reporta os resultados. Se forem planeados testes exploratórios, apresenta os cenários prontos para o utilizador executar. |

* **Histórias e tarefas:** os critérios de aceitação guiam o planeamento e a cobertura de testes.
* **Bugs, defeitos e hotfixes:** o plano começa com o comportamento esperado vs. atual e inclui pelo menos um cenário de regressão que reproduza o defeito.
* **Reconstrução de relatórios:** se a alteração tiver sido feita fora do fluxo, o relatório de qualidade pode ser reconstruído a partir do *issue* do Jira e do *diff*.

---

## Modos de Utilização

| Comando / Exemplo | O que acontece |
|---|---|
| `Implement <JIRA-KEY>` | Corre em modo supervisionado (*supervised*) por defeito e pede confirmação antes de iniciar a implementação. |
| `Implement <JIRA-KEY> autonomously` | Salta *checkpoints* de rotina, mas continua a parar para aprovações obrigatórias e bloqueios. |
| `Implement <JIRA-KEY> interactively` | Pede confirmação em mais *checkpoints* ao longo do fluxo. |
| `Plan only <JIRA-KEY>` | Para após o planeamento e a análise de qualidade. |
| `Dry-run <JIRA-KEY>` | Faz o planeamento sem criar subtarefas no Jira. |
| `Resume <JIRA-KEY>` | Retoma a partir do progresso guardado no repositório partilhado, sem repetir fases concluídas. |
| `Reset <JIRA-KEY>` | Volta a planear e a implementar tudo desde o início. |
| `Reset <JIRA-KEY> subtask <SUBTASK-KEY>` | Volta a implementar só essa subtarefa e as que dependem dela. |
| `Implement <JIRA-KEY> skip plan` | Reutiliza um plano já aprovado; a qualidade continua a ser verificada. |
| `Implement <JIRA-KEY> skip review` | Salta a revisão automática multi-modelo (fica registado no estado e no relatório). |
| `Review feedback <JIRA-KEY>` | Trata comentários de revisão humana no PR existente. |
| `Run e2e for <JIRA-KEY>` | Solicita uma execução de testes *end-to-end*. |
| `Quality report <JIRA-KEY>` | Gera um relatório a partir do plano guardado ou reconstrói-o com base nas evidências disponíveis. |

---

## Integrações e Conectividade

O orquestrador liga-se ao ecossistema de engenharia através de servidores **MCP (Model Context Protocol)** e de uma *skill* dedicada à *cloud*:

* **Configuração inicial:** na primeira utilização, o orquestrador cria um ficheiro de configuração pessoal (`~/.pep/config.yaml`). O utilizador indica nesse ficheiro:
  * os servidores MCP do Jira, Confluence, GitHub e SonarQube, testados um a um;
  * o repositório partilhado de estado;
  * o *profile* de *cloud*;
  * o método de testes E2E.

  O ficheiro não guarda *secrets*.
* **Jira MCP:** lê *issues* e critérios de aceitação, cria subtarefas (após aprovação), atualiza estados (ex.: *In Review*) e publica o relatório de qualidade.
* **SonarQube MCP:** faz a análise estática de código, valida os *quality gates* e deteta vulnerabilidades e *code smells* na fase de entrega.
* **Confluence MCP:** consulta documentação funcional e de arquitetura para apoiar o planeamento e a validação técnica.
* **GitHub MCP:** interage com os repositórios, lê e atualiza *specs*, verifica as *pipelines* de *deploy*, abre *Pull Requests* e gere comentários de revisão.
* **Cloud & AWS Skill (`pep-cloud-access`):** seleciona o *profile* pretendido e carrega as credenciais corretas para a sessão. É modular e já suporta AWS, Azure e GCP.

---

## Colaboração, Segurança e Guardrails

* **Estado partilhado em repositório:**
  * os ficheiros de estado de cada implementação (`state.json`, `quality.json` e `quality-report.md`) ficam num repositório dedicado e partilhado, não presos localmente;
  * vários membros da equipa podem aceder a esses estados, auditar os relatórios (também publicados no Jira) e retomar o trabalho exatamente onde parou;
  * um *lock* por *issue* evita que duas pessoas trabalhem no mesmo ao mesmo tempo.
* **Deploy automático para alterações *safe*:**
  * aplica-se a mudanças de baixo risco definidas como `safe` na *spec* do repositório (`.pep/repo-spec.yaml`), como a alteração de uma métrica num *dashboard* ou a adição de um atributo opcional numa tabela da base de dados;
  * nesses casos, o orquestrador avança com o *deploy* automático para produção via *pipeline* de CI/CD, **mas só se:**
    * a *pipeline* de *deploy* existir;
    * a *spec* do repositório o permitir;
    * a elegibilidade for verificada no planeamento (alterações planeadas) e na implementação (*diff* real);
    * antes do *deploy*, tudo for revalidado: testes, *quality gate*, revisão e, quando aplicável, SonarQube e E2E.
  * **Safe lane (revisão, correção, merge e deploy automáticos):** se a *spec* também tiver `deploy.autoMerge: true` e todas as alterações forem `safe`, basta aprovar o plano. A partir daí, o orquestrador segue sozinho:
    1. faz *push* da *branch* da *feature* e abre os PRs;
    2. corre a revisão automática e corrige os achados, com nova revisão (até 2 rondas);
    3. faz o *merge* dos PRs, respeitando a *branch protection*, os *checks* obrigatórios e eventuais pedidos de alteração humanos;
    4. faz o *deploy* para produção.

    Se algo deixar de ser `safe` ou falhar, volta ao fluxo manual.
* **Controlos obrigatórios:**
  * As verificações de qualidade não podem ser ignoradas e as subtarefas do Jira requerem aprovação do utilizador.
  * Para alterações que **não** estão classificadas como `safe`, o orquestrador não escreve em produção sem pedido explícito e exige validação humana nos passos críticos.
  * O orquestrador não fecha automaticamente o *issue* no Jira no final do fluxo.
