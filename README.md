<p align="center"><img src="icone.png" width="128" alt="Akale Hub"></p>

# Akale Hub

App para macOS que reúne **Claude Code**, **Codex** e **Antigravity CLI** (modelos Gemini) em torno dos seus projetos. Cada pessoa usa as próprias contas e assinaturas.

> Versão inicial, em teste.

## O que faz

- Abre as três IAs em um terminal embutido, na pasta do projeto.
- Guarda contexto, tarefas e decisões em arquivos Markdown do próprio projeto.
- Um gerente monta o plano, sugere a IA para cada tarefa e pede segunda opinião a outra.
- Salva a sessão no GitHub (commit e push).
- Mostra o limite de uso das IAs que você conectar.

## Requisitos

- macOS 26 ou mais novo (Apple Silicon ou Intel).
- Pelo menos uma das CLIs oficiais instalada, com a sua assinatura. O app explica como instalar em "Primeiros passos".
- Git e, para guardar na nuvem, o GitHub CLI (`gh`).

## Instalar

1. Baixe o `.dmg` em [Releases](../../releases).
2. Abra o arquivo e arraste **Akale Hub** para **Applications**.
3. Na primeira vez o macOS bloqueia, porque o app ainda não tem o selo da Apple. Para liberar: **Ajustes do Sistema > Privacidade e Segurança > Abrir Mesmo Assim**.

Para conferir o arquivo baixado: `shasum -a 256 AkaleHub-0.1.2.dmg` deve mostrar
`51a092679d4b57e0f85e862708f21f80043f478d32e7c576faed2001582a13f0`.

## Compilar do código

```bash
scripts/testar.sh               # testes
scripts/montar-app.sh --abrir   # monta e abre o app
scripts/empacotar.sh            # gera o instalador
```

Precisa do Xcode. Detalhes em `docs/arquitetura.md`.

## Contribuir

Veja `CONTRIBUTING.md`. O código é MIT (arquivo `LICENSE`); o nome "Akale Hub" e o logo identificam este projeto e não fazem parte da licença.

## Privacidade

O Akale Hub não tem servidor, não coleta dados e não guarda senhas nem tokens. O que sai do seu computador sai pelas ferramentas oficiais que você conectou (as CLIs de IA, o git e o GitHub CLI).

## Avisos

Projeto independente, sem vínculo, patrocínio ou endosso de Anthropic, OpenAI ou Google. Claude é marca da Anthropic; Codex e OpenAI são marcas da OpenAI; Gemini é marca da Google LLC. Inclui o SwiftTerm (licença MIT, incluída no app).

Gratuito e de código aberto, fornecido como está, sem garantia.
