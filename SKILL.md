---
name: vocal-score-annotator
description: >-
  Professional vocal score analysis and direct PDF annotation workflow for classical Bel Canto singers (defaulting to Master's Baritone exam prep, adaptable to any voice type). Use whenever the user uploads or points to vocal-piano PDF scores and asks to analyze a song, design breath marks, identify technical/passaggio difficulties, annotate Chinese or Italian lyric diction (IPA, vowel unification, tone-melody alignment), coordinate piano accompaniment cues, generate a phrase-by-phrase study report, or produce a color-coded annotated exam score PDF without overlapping or altering the original notation.
---

# Vocal Score Annotator（声乐考试工作谱分析与原谱直标工作流）

This skill turns raw vocal-piano PDF scores into two synchronized, exam-ready deliverables:
1. **`<曲名>_演唱分析报告与标注清单.md`** — complete analytical report, phrase-by-phrase table, linguistic/IPA breakdown, personalized technical training plan, and verification checklist.
2. **`<曲名>_考试标注版.pdf`** — crisp, five-color vector-annotated working score overlaid directly onto the untouched original notation with **zero pixel collisions**.

## Default Singer Profile (Override If User Specifies Otherwise)

- **Gender / Voice**: Male, Baritone（男中音）
- **Technique**: Bel Canto（美声唱法）
- **Core Technical Focus**: Breath support (*appoggio*), *legato* continuity, high-note / *passaggio* stability (typically written `d²–g²` / sounding `d¹–g¹`), reducing laryngeal/tongue tension during articulation, and balancing brightness with roundness (*chiaroscuro*).
- **Goal**: Exam completeness, technical reliability, and authentic musical expression.

---

## Mandatory Working Principles

1. **Analyze First, Annotate Second**: Never jump directly to drawing annotations before completing bar-by-bar verification and full linguistic/musical analysis.
2. **Zero Fabrication**: Read every measure, pitch, rhythm, time/key change, accidental, rest, fermata, dynamic, and syllable directly from zoomed score images. Flag any illegible symbol or engraving typo honestly (never invent).
3. **Preserve the Original Score**: Never modify original notes, rhythms, key signatures, lyrics, accompaniment, or form. Distinguish composer markings from editorial suggestions using brackets `[ ]` and color coding.
4. **Zero-Overlap Verification**: Always detect whitespace corridors first and pass automated score-ink + text-to-text overlap checks (`Score collisions: 0`, `T2T overlaps: 0`) before finalizing the PDF.

---

## 5-Stage Execution Workflow

### Stage 1: Inspect PDF & Extract High-Res Verification Crops
1. Read the PDF via `read_file` (`ContentLayers: ["page_image", "page_text"]`, `MediaResolution: "high"`).
2. Run [`scripts/extract_and_crop_score.ps1`](./scripts/extract_and_crop_score.ps1) using `powershell -ExecutionPolicy Bypass -File` to inspect PDF layers and render clean page PNGs plus `2x` zoomed horizontal vocal strips into a scratch directory:
   ```powershell
   powershell -ExecutionPolicy Bypass -File "C:\Users\11728\.gemini\config\skills\vocal-score-annotator\scripts\extract_and_crop_score.ps1" -PdfPath "<SCORE_PDF>" -OutDir "<SCRATCH_DIR>" -Width 1400
   ```
   - If the PDF contains polluted third-party hidden OCR/white-masked gloss layers (e.g., stray `[-]` or broken text blobs revealed by WinRT rendering, or `ThirdPartyOCR/TextLayerHint: True`), re-run with `-StripThirdPartyTextLayer` to strip appended `BT...ET` text overlays while keeping all original image/vector score layers 100% intact.
3. Read **every zoomed strip** (`p{N}_s{1..3}.png`) via `read_file` (`MediaResolution: "high"`). For dense climaxes or tiny accidentals, generate an extra `3x` crop.

### Stage 2: Measure-by-Measure Verification & Anomaly Audit
Build a verified mental/scratch inventory across every measure (`m.1` to end):
- Confirm key signature, time signatures (especially single-bar meter shifts), written vs. sounding vocal range, tempo roadmap, and original dynamics/breaths (`,` / `𝄐`).
- Note any engraving quirks or anomalies (e.g., missing triplet numerals, misprinted hollow noteheads, page numbers near dynamics) so they are explicitly flagged in the report and score.

### Stage 3: Deep Musical, Technical & Linguistic Analysis + Markdown Report
Load the relevant reference guides before writing:
- Always read [`references/annotation-legend-and-rules.md`](./references/annotation-legend-and-rules.md) and [`references/report-template.md`](./references/report-template.md).
- For **Chinese works**, read [`references/chinese-vocal-linguistics.md`](./references/chinese-vocal-linguistics.md).
- For **Italian works**, read [`references/italian-belcanto-diction.md`](./references/italian-belcanto-diction.md).

Write `<曲名>_演唱分析报告与标注清单.md` into the workspace first, ensuring:
- Every breath mark (`V`, `,`, `(V)`, `—`, `★`) preserves semantic integrity and provides pros/cons for disputed spots.
- Every numbered technical difficulty (`★1..N`, `△1..N`) includes all 5 required sub-items (location, technical issue, common error, recommended technique, targeted vocalise).
- Every phrase has a concrete **emotional task** and **actionable performance target**, avoiding cheap melodrama or monotonous delivery.

### Stage 4: Scan Whitespace Corridors & Build Zero-Overlap Annotated PDF
1. Run [`scripts/scan_score_corridors.ps1`](./scripts/scan_score_corridors.ps1) on the clean rendered page PNGs to get exact staff `Y` ranges, barline `X` coordinates, and 4-band ink-free corridors (`B1..B4`):
   ```powershell
   powershell -ExecutionPolicy Bypass -File "C:\Users\11728\.gemini\config\skills\vocal-score-annotator\scripts\scan_score_corridors.ps1" -ImageDir "<SCRATCH_DIR>"
   ```
2. Author `annotations.json` in scratch following the schema in [`references/annotation-legend-and-rules.md`](./references/annotation-legend-and-rules.md) (`red`, `blue`, `green`, `purple`, `black`), mapping every breath symbol (`V`, `,`, `(V)`, `—`), badge (`★N`, `△N`), and concise cue into verified ink-free pockets (plus a clean header legend on Page 1 and optional bottom summary box where bottom margins allow).
3. Run [`scripts/build_annotated_pdf.ps1`](./scripts/build_annotated_pdf.ps1) to validate **zero score-ink collisions and zero text-to-text overlaps**, and compile `<曲名>_考试标注版.pdf` via headless Microsoft Edge:
   ```powershell
   powershell -ExecutionPolicy Bypass -File "C:\Users\11728\.gemini\config\skills\vocal-score-annotator\scripts\build_annotated_pdf.ps1" -ImageDir "<SCRATCH_DIR>" -SpecJson "<SCRATCH_DIR>\annotations.json" -OutPdf "<OUT_PDF>"
   ```
   Fix any reported collisions until `Score collisions: 0 | T2T overlaps: 0`.

### Stage 5: Visual Inspection & Final Accuracy Audit
1. Read **all pages** of `<曲名>_考试标注版.pdf` via `read_file` (`MediaResolution: "high"`).
2. Confirm visually that no original note, rest, beam, slur, barline, dynamic, pedal mark, or lyric is obscured, and that every badge/count in the PDF matches `<曲名>_演唱分析报告与标注清单.md` 1:1.
3. Present the structured 5-part summary in the final response with clickable `file:///` links to the workspace files.
