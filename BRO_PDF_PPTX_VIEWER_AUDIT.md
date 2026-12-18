# BRO Chat — PDF & PPTX Viewer Audit

**Date**: December 17, 2026
**Scope**: Document viewing capabilities for PDF and PowerPoint files in chat attachments

---

## Executive Summary

| Feature | Status | Viewer Type | Backend Support |
|---------|--------|-------------|-----------------|
| **PDF Viewer** | ❌ Missing | None | ❌ N/A |
| **PPTX Viewer** | ❌ Missing | None | ❌ N/A |
| **PDF Download** | ✅ Working | External app | ✅ Via share/download |
| **PPTX Download** | ✅ Working | External app | ✅ Via share/download |

**Verdict: No in-app PDF or PPTX viewers. Users must download and open in external apps (Google Drive, Microsoft Office, etc.).**

---

## 1. MIME Type Support

### In `attachment_media.dart` (lines 94-110)

```dart
static String _mimeFor(String fileName) {
  final lower = fileName.toLowerCase();
  if (lower.endsWith('.png')) return 'image/png';
  if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) {
    return 'image/jpeg';
  }
  if (lower.endsWith('.gif')) return 'image/gif';
  if (lower.endsWith('.webp')) return 'image/webp';
  if (lower.endsWith('.mp4')) return 'video/mp4';
  if (lower.endsWith('.mov')) return 'video/quicktime';
  if (lower.endsWith('.webm')) return 'video/webm';
  if (lower.endsWith('.mp3')) return 'audio/mpeg';
  if (lower.endsWith('.wav')) return 'audio/wav';
  if (lower.endsWith('.pdf')) return 'application/pdf';
  if (lower.endsWith('.zip')) return 'application/zip';
  return 'application/octet-stream';
}
```

**Supported document types:**
| Extension | MIME Type |
|-----------|-----------|
| `.pdf` | `application/pdf` |
| `.zip` | `application/zip` |

**Noted but NOT listed in MIME table:**
| Extension | Expected MIME |
|-----------|---------------|
| `.pptx` | `application/vnd.openxmlformats-officedocument.presentationml.presentation` |
| `.ppt` | `application/vnd.ms-powerpoint` |
| `.docx` | `application/vnd.openxmlformats-officedocument.wordprocessingml.document` |
| `.doc` | `application/msword` |
| `.xlsx` | `application/vnd.openxmlformats-officedocument.spreadsheetml.sheet` |
| `.xls` | `application/vnd.ms-excel` |

---

## 2. Attachment Display (`_AttachmentContent`)

### Code Path (`chat_screen.dart:4701-4846`)

```dart
if (attachment['kind'] == 'image') {
  // Image preview with zoom, tap to fullscreen
  return Column(...);
}

return InkWell(
  onTap: () => launchUrl(url, mode: LaunchMode.externalApplication),
  onLongPress: () => _showAttachmentActions(...),
  child: Row(...), // File icon + filename + "Tap to open"
);
```

**For all non-image attachments:**
- ❌ No preview thumbnail
- ❌ No inline display
- ✅ Shows file icon + filename
- ✅ "Tap to open" label
- ✅ **Opens in external app** via `launchUrl()`

### Image Handling

Images (`kind == 'image'`) get:
- ✅ Thumbnail preview in list
- ✅ Tap → fullscreen with zoom (InteractiveViewer)
- ✅ Long-press → download/share actions
- ✅ Error handling → retry button

### Video Handling

Videos fall into the "else" branch:
- ❌ No video thumbnail preview
- ❌ No inline player
- ✅ Tap → opens in external player
- ✅ Long-press → download/share actions

---

## 3. Dependencies Check (`pubspec.yaml`)

Found in dependencies:
- ✅ `url_launcher: ^6.3.2` — for opening external URLs
- ❌ **No PDF viewer library** (`syncfusion_pdf_viewer`, `pdfx`, `flutter_pdfview`)
- ❌ **No PPTX viewer library** (`syncfusion_presentation_viewer`, `pptx_viewer`)
- ❌ **No document viewer library** (`flutter_ghx`, `native_document_viewer`)

---

## 4. External App Launch Flow

When user taps a PDF or PPTX:

1. `launchUrl(url, mode: LaunchMode.externalApplication)`
2. OS opens with default handler:
   - **Android**: Google Drive, Microsoft Office, Adobe Acrobat
   - **iOS**: Files app → Preview, or external app
   - **Web**: Browser tries to download or open

**Issues on Web**:
- PDF may open in browser tab instead of inline
- PPTX downloads directly (browsers don't render PPTX natively)

---

## 5. Database / Storage

### Storage Path
```
chat-files/<conversation_id>/<sender_id>/<uuid>-<original_name>
```

### MIME Detection
```dart
final kind = AttachmentKind.fromMime(object['mimetype'] as String?);
```

In `supabase.dart`, attachments store:
- `path` — storage object path
- `name` — original filename
- `mimetype` — MIME type
- `size` — file size in bytes

---

## 6. Error Handling

### PDF/PPTX Failures

If external app not installed:
- `launchUrl()` throws `PlatformException`
- Caught in `_downloadAttachment()` error handler
- Shows generic error: "This file isn't ready yet. Try again in a moment."

⚠️ **User gets unclear error** — should detect "no app found" vs "file corrupt"

---

## 7. Test Coverage

| Test Type | Coverage |
|-----------|----------|
| MIME detection | ✅ `_mimeFor()` test mapping |
| File size limit | ✅ 64MB max in `attachment_media.dart` |
| Filename sanitization | ✅ `_safeFileName()` |
| Download flow | ✅ `download()` method |
| Share flow | ✅ `share()` method |
| **PDF preview** | ❌ None |
| **PPTX preview** | ❌ None |

---

## 8. Recommendations

### ✅ Keep (No Changes Needed)
1. **All download/share logic** — works correctly with signed URLs
2. **File size limits** — 64MB prevents abuse
3. **RLS enforcement** — Supabase storage policies ensure only participants can access

### 🟡 Improve
1. **Error messaging for PDF/PPTX**: Detect "no app found" and show actionable message
2. **File icons**: Add specific PPTX icon vs generic file

### 🔴 Critical
**No in-app PDF or PPTX viewer.** This is a missing feature, not a bug.

---

## 9. Implementation Options

| Option | Effort | Notes |
|--------|--------|-------|
| **PDFx** | Medium | Cross-platform `pdfx` package, supports Android/iOS/web |
| **Syncfusion** | Medium | Commercial, excellent PPTX support, requires license |
| **Native WebView** | Short | Use `webview_flutter` for PDF.js on web, `WKPDFViewController` on iOS |
| **External Link** | ✅ Current | Users must download → open externally |

### Recommended Implementation (PDFx)

Add to `pubspec.yaml`:
```yaml
pdfx: ^2.0.0
```

Add preview in `_AttachmentContent`:
```dart
if (attachment['kind'] == 'pdf') {
  return PdfPreview(objectPath: url, fileName: name);
}
```

Create `PdfPreview` widget:
- Use `PdfController` for page navigation
- Show page count from document metadata
- Add "Open externally" button

### Recommended Implementation (PPTX)

Add to `pubspec.yaml`:
```yaml
pptx_viewer: ^0.1.0  # Or syncfusion
```

Create `PptxPreview` widget:
- Show slide count from XML
- Horizontal scroll for slides
- Zoom support

---

## 10. Summary Table

| Feature | UI | Backend | Database | Status |
|---------|-----|---------|----------|--------|
| **PDF Viewer** | ❌ Missing | ❌ N/A | ❌ N/A | ❌ Not implemented |
| **PDF Download** | ✅ Action sheet → Download | ✅ `attachmentUrl()` | ✅ Storage + RLS | ✅ Complete |
| **PDF Share** | ✅ Action sheet → Share | ✅ Downloads + `share_plus` | ✅ Storage + RLS | ✅ Complete |
| **PPTX Viewer** | ❌ Missing | ❌ N/A | ❌ N/A | ❌ Not implemented |
| **PPTX Download** | ✅ Action sheet → Download | ✅ `attachmentUrl()` | ✅ Storage + RLS | ✅ Complete |
| **PPTX Share** | ✅ Action sheet → Share | ✅ Downloads + `share_plus` | ✅ Storage + RLS | ✅ Complete |

---

## 11. File Locations

| File | Purpose | Lines |
|------|---------|-------|
| `attachment_media.dart` | Download/save/share implementation | 1-118 |
| `_showAttachmentActions` | Attach actions UI | 4559-4628 |
| `_downloadAttachment` | Download handler | 4630-4683 |
| `_shareAttachment` | Share handler | 4685-4699 |
| `_AttachmentContent` | Image/video/document display | 4701-4846 |
| `_Bubble` | Media in message bubbles | 4335-4557 |

---

## 12. Additional Document Types Not Listed

The MIME table in `attachment_media.dart` does not include common office documents:

| File Type | Should Add MIME |
|-----------|-----------------|
| `.docx` | `application/vnd.openxmlformats-officedocument.wordprocessingml.document` |
| `.doc` | `application/msword` |
| `.xlsx` | `application/vnd.openxmlformats-officedocument.spreadsheetml.sheet` |
| `.pptx` | `application/vnd.openxmlformats-officedocument.presentationml.presentation` |
| `.ppt` | `application/vnd.ms-powerpoint` |

These would still need download/share only (no preview) without a viewer library.

---

## Verdict

**PDF and PPTX files can be downloaded and shared, but there is NO in-app viewing.** Users must open these files in external applications.

**Recommended Next Steps:**
1. Add `pdfx` dependency for PDF viewing
2. Create `_PdfContent` widget for inline preview
3. Add MIME support for `.pptx`, `.docx`, `.xlsx`
4. Implement slide/document preview for all supported types

---

*Report generated by autonomous analysis. No code changes made.*