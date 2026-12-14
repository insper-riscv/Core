# Diagramas do Core

🌐 [Português](FIGURAS.md) · [English](../../en/figuras/FIGURAS.md)

Os diagramas do pipeline, dos estágios e do módulo `multdiv` são escritos em TikZ. Cada fonte `.tex` gera um SVG claro e um escuro.

## 1. Arquivos

| Arquivo em `docs/figuras/` | Conteúdo |
| :--- | :--- |
| `tema.tex` | As cores dos dois temas |
| `estilo.tex` | Os formatos de blocos, setas e rótulos |
| `<nome>.tex` | A fonte de um diagrama |
| `<nome>-light.svg` e `<nome>-dark.svg` | As versões geradas, com o texto em curvas |
| `build.sh` | A geração e a conferência |

## 2. Gerar os diagramas

O computador precisa do TeX Live (com TikZ, `helvet` e `lmodern`), do `dvisvgm` e do `pdftoppm`.

1. Edite a fonte `.tex` do diagrama, ou `tema.tex` para mudar uma cor.
2. Gere as duas versões de todos os diagramas.

```bash
bash docs/figuras/build.sh
```

3. Envie a fonte junto com os SVG gerados.

A geração também atualiza `docs/img/multi-stage-rv32m_pipeline_final-Pipeline.jpg`, a cópia em JPG do pipeline claro.

## 3. Conferir os diagramas

O comando abaixo falha quando um SVG falta ou quando a fonte mudou depois da última geração, e não precisa do TeX. O CI o roda em cada Pull Request.

```bash
bash docs/figuras/build.sh --check
```

## 4. Usar num documento Markdown

O GitHub escolhe a versão pelo tema de quem lê. O caminho é relativo ao documento.

```html
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../figuras/pipeline-dark.svg">
  <img src="../../figuras/pipeline-light.svg" alt="Pipeline de 5 estágios do Core">
</picture>
```

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../LICENSE).
