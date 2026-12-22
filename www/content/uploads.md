---
title: File uploads
description: Accept files from forms in zokor with limits on type and size, filenames that are safe to store, and clear errors for anything unexpected.
api: Ctx.upload, uploads_allowing, with_max_file_bytes, file, files_for
---

Say what you accept. Anything else is refused before your code sees it.

```slang
fn upload_avatar(c: zokor.Ctx[App]) -> http.Response {
    let rules = zokor.with_max_file_bytes(
        zokor.uploads_allowing(["image/png", "image/jpeg"]), 1048576);

    let r = c.upload(rules);
    guard let form = r else let e = err_of(r) {
        return zokor.respond_with(c.errors, e.code, e.detail, c.request_id);
    }
    guard let avatar = zokor.file(form, "avatar") else {
        return zokor.respond_fields(c.errors, "validation_failed",
            [zokor.field("avatar", "is required")], c.request_id);
    }

    // avatar.data, avatar.filename, avatar.content_type
    return zokor.no_content();
}
```

`zokor.files_for(form, "docs")` returns every file of an `<input multiple>`, and `zokor.value(form, "title")` reads an ordinary field.

> [!WARNING]
> The server also limits whole requests to 16 KB by default, which is too small for most files. Raise `MAX_REQUEST_BYTES`, or set `max_request_bytes` on the server's settings.

## Safe filenames

A browser can claim a file is called `../../etc/passwd`. zokor keeps only the last part, removes control characters and leading dots, and gives you `passwd`. `avatar.filename` is safe to use as a file name. The original is in `avatar.raw_filename`, for logging only.

## Limits

Start from `zokor.default_uploads()` or `zokor.uploads_allowing(types)`, then add `with_max_file_bytes`, `with_max_total_bytes`, `with_max_files` or `with_extensions`.

| Problem | Answer |
|---|---|
| Too big | `413` |
| A type or extension you do not allow | `415` |
| A form that is cut short or badly made | `400` |

A form is held in memory, not streamed to disk, so `with_max_total_bytes` is also your memory limit per upload.
