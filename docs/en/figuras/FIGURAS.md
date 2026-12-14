# Core diagrams

🌐 [Português](../../pt-br/figuras/FIGURAS.md) · [English](FIGURAS.md)

The diagrams of the pipeline, the stages and the `multdiv` module are written in TikZ. Each `.tex` source produces a light SVG and a dark one.

## 1. Files

| File in `docs/figuras/` | Content |
| :--- | :--- |
| `tema.tex` | The colors of both themes |
| `estilo.tex` | The shapes of blocks, arrows and labels |
| `<name>.tex` | The source of one diagram |
| `<name>-light.svg` and `<name>-dark.svg` | The generated versions, with text as paths |
| `build.sh` | Generation and check |

## 2. Generate the diagrams

The computer needs TeX Live (with TikZ, `helvet` and `lmodern`), `dvisvgm` and `pdftoppm`.

1. Edit the `.tex` source of the diagram, or `tema.tex` to change a color.
2. Generate both versions of every diagram.

```bash
bash docs/figuras/build.sh
```

3. Send the source together with the generated SVG files.

The generation also updates `docs/img/multi-stage-rv32m_pipeline_final-Pipeline.jpg`, the JPG copy of the light pipeline.

## 3. Check the diagrams

The command below fails when an SVG is missing or when the source changed after the last generation, and it does not need TeX. The CI runs it on every Pull Request.

```bash
bash docs/figuras/build.sh --check
```

## 4. Use in a Markdown document

GitHub picks the version from the theme of the reader. The path is relative to the document.

```html
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../figuras/pipeline-dark.svg">
  <img src="../../figuras/pipeline-light.svg" alt="5-stage pipeline of the Core">
</picture>
```

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../LICENSE).
