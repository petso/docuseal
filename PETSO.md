# Petso modifications

This repository is a modified version of [DocuSeal](https://github.com/docusealco/docuseal), distributed under the
same AGPLv3 license with Section 7(b) Additional Terms. It runs Petso's self-hosted signing service. The original
DocuSeal attribution is kept in every interactive user interface, as the additional terms require.

The `petso` branch is always an upstream release tag plus the commits below. Nothing else is changed.

## What is added

`POST /api/templates/pdf` creates a template from PDF documents with fields placed by coordinates. It accepts the
same body as the DocuSeal cloud API so the Petso backend can use either one:

```json
{
  "name": "Certificat",
  "external_id": "{\"source\":\"petso\",...}",
  "documents": [{
    "name": "certificate.pdf",
    "file": "https://petso-adoption-attempts-documents.s3.amazonaws.com/... or base64",
    "fields": [{ "name": "Mention", "type": "text", "areas": [{ "page": 1, "x": 0.1, "y": 0.1, "w": 0.8, "h": 0.3 }] }]
  }]
}
```

- Pages are 1-based like the cloud API. Coordinates are fractions of the page (0 to 1).
- A template is always created. Unlike the cloud API, an existing `external_id` is not updated in place.
- The server only downloads `file` URLs over https from hosts listed in `PETSO_TEMPLATE_PDF_ALLOWED_HOSTS`
  (comma-separated). Without it, only base64 files are accepted.
- It reuses the open-source edition's own upload code (`Templates::CreateAttachments`), the same path as uploading a
  PDF in the admin screen.

### Framing the signing form

Rails forbids other sites from framing DocuSeal pages (`X-Frame-Options: SAMEORIGIN`). When `PETSO_FRAME_ANCESTORS`
lists origins (e.g. `https://adoptant.petso.fr`), the signing pages only (`/s/...`, `/d/...`, `/success`) are served
with a `frame-ancestors` directive limited to them instead. Every other page, including the admin screens, keeps the
default protection. Values that are not plain origins are ignored.

Files: `lib/petso/frame_ancestors_middleware.rb`, `config/initializers/petso.rb`,
`spec/requests/petso_frame_ancestors_spec.rb`.

### Instance stylesheet for the signing form

When `PETSO_SIGNING_FORM_CSS` is the path of a CSS file, its content is inlined at the end of the `<head>` of the
signing pages only, so the form matches the app that frames it. The stylesheet must keep the DocuSeal attribution
visible (it can restyle it, not hide it). Petso's stylesheet lives in the private `petso-infra` repository.

Files: `lib/petso/signing_form_style_middleware.rb`, `config/initializers/petso.rb`,
`spec/requests/petso_signing_form_style_spec.rb`.

### Signing form folded on a computer

When `PETSO_SIGNING_FORM_MINIMIZE_ON_DESKTOP=true`, the signing form starts with its sheet folded behind DocuSeal's own
"Continue" button when the main pointer is a mouse or a trackpad, so the signer can read the document first. Phones and
tablets keep DocuSeal's behaviour (the sheet opens at once). The middleware adds `data-minimize-on-desktop="true"` to
the `<submission-form>` element of the signing pages, so DocuSeal's views are untouched; the form reads it like its other
options.

Files: `lib/petso/signing_form_minimize_middleware.rb`, `config/initializers/petso.rb`, one option in
`app/javascript/form.js`, one prop and one condition in `app/javascript/submission_form/form.vue`,
`spec/requests/petso_signing_form_minimize_spec.rb`.

### Attribution line on the signing page

Under the document, the signing page reads "Signature électronique gérée par DocuSeal" ("Electronic signature managed
by DocuSeal" in other languages) instead of "Powered by DocuSeal - open source documents software". It still names
DocuSeal and links to it, and the DocuSeal logo above the document is unchanged. Only the signing page uses it; the
other pages keep DocuSeal's own line.

Files: `app/views/petso/_signing_attribution.html.erb`, `config/locales/petso.yml`, one `render` line in
`app/views/submit_form/show.html.erb`, `spec/requests/petso_signing_attribution_spec.rb`.

### Template API files

Files: `config/routes/petso.rb` (plus one `draw(:petso)` line in `config/routes.rb`),
`app/controllers/api/petso_templates_pdf_controller.rb`, `lib/petso/create_template_from_pdf.rb`,
`spec/requests/petso_templates_pdf_spec.rb`.

## How it stays up to date

- `.github/workflows/petso-sync.yml` checks every week for a new upstream release, re-applies the Petso commits on
  top of it, runs the tests and updates the `petso` branch. If the commits no longer apply or a test fails, the run
  fails and the branch stays on the previous release.
- `.github/workflows/petso-image.yml` builds the Docker image on every update of the `petso` branch and publishes it
  as `ghcr.io/petso/docuseal:<upstream version>-petso`.
- Deployment stays a manual, reviewed step in the private `petso-infra` repository.
