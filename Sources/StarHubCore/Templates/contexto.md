# {{nome}}

## Objetivo
_Em uma ou duas frases, o que este projeto quer alcançar._

## Para quem e por quê
_Quem usa, que problema resolve hoje._

## Pronto da primeira versão
- [ ] _Critério que dá para conferir de fora_

## Regras e restrições
- **Segredos fora do repositório:** senhas, tokens e logins nunca são commitados. `.env` local, sempre no `.gitignore`.
- **Git:** commits pequenos, em português, no imperativo. Nunca force push nem reescrever histórico.
- `CLAUDE.md` e `AGENTS.md` são gerados a partir deste arquivo. Não edite à mão.

## Roteamento
| Tipo de tarefa | IA |
| --- | --- |
| Arquitetura, especificação, escrita, revisão de design | Claude |
| Implementação de código, testes, refatoração | Codex |
| Pesquisa, documentos longos, comparação de fontes | Gemini |
| Revisão e segunda opinião | Uma IA diferente da que executou |

## Status atual
Projeto criado em {{data}}. Nada feito ainda.

## Forma de trabalhar
Ao terminar uma tarefa, a IA resume o que mudou em até 5 linhas e aponta as decisões tomadas no caminho. Decisões difíceis de desfazer são consultadas antes.
