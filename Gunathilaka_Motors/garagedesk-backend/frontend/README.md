# Staff web app styles (Tailwind CSS)

The staff pages in `src/main/resources/templates/staff/` use Tailwind classes. The finished stylesheet,
`src/main/resources/static/css/app.css`, is already built and included, so the server runs without this step.

Rebuild it after you add or change classes in a template:

1. Download the Tailwind **standalone** program (one file, no Node.js needed) from the Tailwind CSS releases page:
   `tailwindcss-windows-x64.exe`, and save it in this folder as `tailwindcss.exe`.
2. From the project folder (the one with `pom.xml`):
   ```
   frontend\tailwindcss.exe -i frontend\tailwind.css -o src\main\resources\static\css\app.css --minify
   ```
   Add `--watch` while you work on pages, and run the server with `THYMELEAF_CACHE=false`.

Shared looks (`btn`, `card`, `input`, `badge`, `table`, ...) are defined in `tailwind.css`.

Why no CDN: the pages' Content-Security-Policy only allows files from this server, and a built file is faster and
works without internet on the garage network.
