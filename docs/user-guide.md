# User guide

This guide is for the people who put a website on the server. You have no
access to the server itself. Your administrator gives you an account to upload
the files.

## What you get

Ask your administrator for:

- the host name and the SFTP port, for example `node.example.com` and `3092`
- your user name. It is a number, the ID of your site, such as `9001`
- your password
- the address of the web client, such as `https://node.example.com/sftpgo/web/client/login`

The first password is the same as the user name. Change it the first time you
log in, see [Change your password](#change-your-password).

## Upload the files

Your account opens directly on the root of the site. A file you upload as
`/index.html` is the home page.

```mermaid
flowchart LR
    Y[Your computer] -- "SFTP, scp<br/>port given by the admin" --> S[SFTP server]
    Y -- "browser<br/>web client" --> S
    S --> R[("root of your site")]
    V[Visitors] -- "https://www.example.com" --> N[nginx] --> R
    N -- ".php files" --> P[PHP] --> R
```

With the `sftp` command:

```sh
sftp -P 3092 9001@node.example.com
```

Once connected:

```text
lcd /path/to/site
put -r *
```

With `scp`:

```sh
scp -P 3092 -r ./site/* 9001@node.example.com:/
```

Any SFTP client works too, such as FileZilla, WinSCP, `rclone` or `lftp`.
Choose the SFTP protocol, not FTP, and set the port your administrator gave
you.

rsync does not work. Use one of the tools above.

From a browser, the web client lets you upload, download, rename and delete
files without installing anything.

## How the site is served

The server is nginx. The home page of a folder is `index.html`, `index.htm`
or `index.php`, in that order. A folder without one of them shows an error,
unless your administrator turned on the file listing.

nginx does not read `.htaccess` files. Rewrite rules, redirects, access
rules and custom headers are set by your administrator. Many PHP
applications, such as WordPress with pretty links, need a rewrite rule. Ask
for it when you install one.

The PHP version and its limits are set by your administrator too: memory,
upload size, execution time. Your code cannot change them with `ini_set()`
or `php.ini`.

By default a form on your site cannot receive a file bigger than 1 MB. The
visitor gets the error `413 Request Entity Too Large`. If your site takes
bigger uploads, tell your administrator the size you need.

The site has no database of its own. If your application needs one, ask
your administrator for its host, name, user and password.

## Send mail

PHP `mail()` does not send anything. Configure your application to send
through SMTP. The server gives the settings to PHP as environment variables,
read them with `getenv()`:

```php
$host = getenv('SMTP_HOST');
$port = getenv('SMTP_PORT');
```

The other variables are `SMTP_USERNAME`, `SMTP_PASSWORD`, `SMTP_ENCRYPTION`
and `SMTP_TLSVERIFY`. If your application only takes its settings in a form,
ask your administrator for the values.

## Change your password

Log in to the web client and open your profile. Choose a password that you
use nowhere else.

If you lost it, ask your administrator to set a new one.

## Privacy

All the sites of the server run as the same system user. The code of another
site on the same server can read your files, including the passwords in your
configuration files. Ask your administrator if your site needs to be kept
apart.
