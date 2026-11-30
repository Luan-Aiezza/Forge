# Contribuindo

- **Antes de implementar uma feature**, veja como o Godot faz (`~/Documents/GitHub/godot`) e cite o arquivo na ADR ou no comentário;
  o plano em [`Docs/PLANO.md`](Docs/PLANO.md) e as ADRs em [`Docs/adr`](Docs/adr/README.md) mandam no formato e na API.
- **Uma feature por vez, com teste.** Toda mudança de formato ou API nasce de uma ADR (status *Proposta* até o Gate aprovar).
- Testes: `swift test --disable-sandbox`. Testes de render pedem GPU Metal e se ignoram sem ela; imagens de referência
  nunca são criadas sozinhas (`FORGE_UPDATE_GOLDEN=1` atualiza de propósito — veja [`TESTES_DE_RENDER`](Docs/TESTES_DE_RENDER.md)).
- Estilo: `swiftlint lint --strict` precisa passar (o CI usa `--strict`). Swift 6 em modo estrito; sem `Mirror`, sem `as!` nos módulos.
- **Fuzz e modelo de referência:** parsers, `diff`, prefabs e a hierarquia têm testes aleatórios contra um modelo; ao mexer neles, rode a suíte inteira.
- Commits pequenos, em português, no imperativo ("adiciona", "corrige"). Branch por feature; `main` sempre verde.
- Segredos, binários e assets da Apple (templates `.sks`) **não** entram no git (`Fixtures/sks/apple` é ignorado; use `Fixtures/sks/own`, gerado por `sks-fixture-gen`).
- Termos: o lint barra "master" (`inclusive_language`); a faixa de áudio principal chama-se `mainBus` no código (o nome do bus em arquivo continua "Master").

A licença e o nome definitivo ainda não foram decididos (Gate 0, etapa 0B.2).
