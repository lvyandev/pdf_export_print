# pdf_export_print_form

Zero-config adapter package bridging `junny_form` (`JunnyFormController` / `JunnyFormSchema` / `JunnyFormSnapshot`) to `pdf_export_print` 1.0.0.

## Quick Start

```dart
// 1. Inside an edit / detail page (auto-perceives mounted + headless schema fields)
await formController.openPrintPreview(
  context,
  title: '采购申请单',
  approvals: approvalRecords,
);

// 2. Inside a list page (no EditPage mount needed; single or batch)
await orderSchema.openPrintPreview(
  context,
  data: businessJson,
);
```
