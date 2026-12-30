## 1.2.0 - 2026-12-30

- Upgrade dependencies to `junny_form ^0.11.0` and `pdf_export_print ^1.5.0`.
- **Subtable image/attachment & signature mapping**: Pass `attachmentUrlResolver` into `_mapSubtable` to resolve structured `PrintImageSource` / `PrintAttachmentItem` lists (avoiding filename-as-URL 404s and raw `Map.toString()` leakage); evaluate `_mapFieldKind` before skipping attachments so `formatHint == 'signature'` fields resolve through `attachmentUrlResolver` without duplicating into the attachment gallery.
- **RichText, custom field safety, authoritative summaries & IO-02 metadata isolation**: Support `richText` formatHint, add optional `customFieldValueMapper` with safe readable-text fallback, pass through authoritative `summaries`/`summaryTexts` to `PrintFormSubtable`, and strip all `authorizedVisible == false` keys (including nested v3 `attachments` container keys) from `PrintFormSnapshot.metadata`.

## 1.1.1 - 2026-12-30

- Upgrade dependency to `pdf_export_print ^1.4.0`.
- Pass through `onPrintBatch` and `onShareBatch` callbacks in `JunnyFormSchemaPrintX.openBatchPrintPreview`.

## 1.1.0 - 2026-12-30

- Upgrade dependency to `pdf_export_print ^1.3.0`.
- Add `subtableVisibilityOverrides` across `JunnyFormPrintMapper`, `JunnyFormControllerPrintX`, and `JunnyFormSchemaPrintX` (matching PC `printShowWhen` conditional subtable visibility while strictly preserving IO-02 `authorizedVisible`).
- Pass through `availablePresets`, `onPresetSelected`, `onSavePreset`, `presetStore`, and `persistenceKey` in `openPrintPreview` and `openBatchPrintPreview`.

## 1.0.1 - 2026-12-30

- Upgrade dependency to `pdf_export_print ^1.2.0` and expose optional `rebuildPreviewOnChange` parameter on `openPrintPreview` / `openBatchPrintPreview` for flicker-free warm previewer updates.

## 1.0.0 - 2026-12-29

- Initial release of `pdf_export_print_form` bridging `junny_form ^0.10.0` to `pdf_export_print ^1.0.0`:
  - `JunnyFormPrintMapper`: lossless conversion from `JunnyFormSnapshot` to `PrintFormSnapshot` / `PrintDocument`, preserving sections, 24-grid spans, formatted display text, subtable columns/summaries, attachments/images, IO-02 permission intersection, and IO-03 `0`/`false` semantics.
  - `JunnyFormControllerPrintX`: one-line `toPrintSnapshot`, `toPrintDocument`, `buildPdfBytes`, and `openPrintPreview` for mounted/virtualized edit & detail pages.
  - `JunnyFormSchemaPrintX`: one-line `toPrintSnapshot`, `toPrintDocument`, `buildBatchDocuments`, `openPrintPreview`, and `openBatchPrintPreview` for list-page printing without mounting form widgets.
