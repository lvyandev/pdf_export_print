## 1.0.1 - 2026-12-30

- Upgrade dependency to `pdf_export_print ^1.2.0` and expose optional `rebuildPreviewOnChange` parameter on `openPrintPreview` / `openBatchPrintPreview` for flicker-free warm previewer updates.

## 1.0.0 - 2026-12-29

- Initial release of `pdf_export_print_form` bridging `junny_form ^0.10.0` to `pdf_export_print ^1.0.0`:
  - `JunnyFormPrintMapper`: lossless conversion from `JunnyFormSnapshot` to `PrintFormSnapshot` / `PrintDocument`, preserving sections, 24-grid spans, formatted display text, subtable columns/summaries, attachments/images, IO-02 permission intersection, and IO-03 `0`/`false` semantics.
  - `JunnyFormControllerPrintX`: one-line `toPrintSnapshot`, `toPrintDocument`, `buildPdfBytes`, and `openPrintPreview` for mounted/virtualized edit & detail pages.
  - `JunnyFormSchemaPrintX`: one-line `toPrintSnapshot`, `toPrintDocument`, `buildBatchDocuments`, `openPrintPreview`, and `openBatchPrintPreview` for list-page printing without mounting form widgets.
