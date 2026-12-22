---
title: Mail
description: Send email from zokor over SMTP with text, HTML and attachments, required TLS, and errors that tell you whether trying again could help.
api: mailer_from_config, new_mail, Mailer.send, MailError
---

zokor speaks SMTP, so it works with SES, Mailgun, Postmark, Gmail or your own server.

```slang
let mr = zokor.mailer_from_config(cfg);
guard let mailer = mr else let e = err_of(mr) { println(e); exit(1); }

let mail = zokor.new_mail("Ada <ada@example.com>", "Your receipt",
                          "Thanks for your order.");
mail.html = "<p>Thanks for your order.</p>";
mail.attach("receipt.pdf", "application/pdf", pdf);

let r = mailer.send(mail);
guard let sent = r else let e = err_of(r) {
    println(e.detail);
}
```

`mail.cc` and `mail.bcc` are lists of addresses. `mail.header(name, value)` adds a header.

## Settings

`SMTP_URL` chooses the server and how to connect:

| Form | Connection |
|---|---|
| `smtps://user:pass@host:465` | Encrypted from the start |
| `smtp://user:pass@host:587` | Upgrades to TLS. A server that cannot is refused. |
| `smtp+plain://localhost:1025` | No encryption, for a test server on your machine |

`SMTP_FROM` is the default sender. `SMTP_TIMEOUT` (30s), `SMTP_HELO` and `SMTP_CA_FILE` are optional.

> [!TIP]
> In development, run [Mailpit](https://mailpit.axllent.org) and point `SMTP_URL` at `smtp+plain://localhost:1025`. You can read every mail in a browser and nothing leaves your machine.

## When sending fails

`e.permanent` answers the only question that matters: could trying again help?

- **`false`**: a timeout, a dropped connection, or a busy server. Try again.
- **`true`**: a bad address, or a refusal. It will fail the same way every time.

Send mail from a [background job](jobs.md): return `err` when it is worth retrying, and log it and return `ok` when it is not.

A mail is checked before connecting. `e.problems` lists every bad field, such as `cc[1]` or `attachments[0].filename`. A line break in a subject or header is refused, so nobody can slip in extra headers.

## Limits

At most 100 recipients per mail, and one connection for each mail. OAuth sign-in to mail servers and non-ASCII addresses are not supported yet.
