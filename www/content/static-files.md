---
title: Static files
description: Serve a folder of images, styles and scripts from a zokor service with caching, ranges and index pages, and no way out of the folder.
api: files_at, Router.files
---

```slang
let mr = zokor.files_at("/assets", "./public");
guard let assets = mr else let e = err_of(mr) { println(e); exit(1); }
r.files(assets);
```

`GET /assets/logo.png` now answers with `./public/logo.png`. Your own routes come first; files answer only what no route claims.

## Caching

By default browsers check for a new version every time, which is cheap because unchanged files answer `304`. If your file names contain a hash, let browsers keep them:

```slang
assets.max_age = 31536000;     // one year
assets.immutable = true;
```

## What is handled

- A folder answers with its `index.html`.
- Part of a file can be requested, so video can seek and downloads can resume.
- The content type comes from the extension.
- Nothing outside the folder is reachable. `..`, hidden files such as `.env`, and links that point elsewhere are all `404`.

> [!NOTE]
> Files are read into memory, up to 64 MB each. This suits an app's own assets. For large or very popular files, put a CDN in front.
