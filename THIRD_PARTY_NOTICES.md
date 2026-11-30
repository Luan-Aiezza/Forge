# Avisos de terceiros

## Godot Engine (MIT)

Partes do Forge são **portes de comportamento e de algoritmos do Godot 4.8-dev** (referência: `~/Documents/GitHub/godot`), entre elas:
`ForgeMath` (funções escalares, `Transform2D`, `Color`, triangulação por ear clipping, política de stretch), a física 2D
(`ForgePhysics`: SAT, solver de corpos rígidos, `move_and_slide`), a ordenação de desenho por contagem, o relógio de passo fixo
(`MainTimerSync`), o modelo de entrada (carimbos de quadro) e o mapeamento de blend. Cada trecho porta aponta o arquivo de origem nos comentários.
O texto da licença do Godot, que precisa acompanhar essas partes, é:

```
Copyright (c) 2014-present Godot Engine contributors (see AUTHORS.md).
Copyright (c) 2007-2014 Juan Linietsky, Ariel Manzur.

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
```

## Swift Syntax (Apache 2.0 com exceção de runtime)

O macro `@Component` (`ForgeSceneMacros`) usa `swift-syntax` (swiftlang/swift-syntax) apenas em tempo de compilação, no alvo do macro.
Licença e avisos: <https://github.com/swiftlang/swift-syntax/blob/main/LICENSE.txt>

## O que **não** vem de terceiros

Os arquivos `.sks` em `Fixtures/sks/apple` são templates da Apple, **não** redistribuíveis, e ficam fora do git. As fixtures em
`Fixtures/sks/own` são geradas pelo próprio projeto (`sks-fixture-gen`).
