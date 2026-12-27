# Uploading the final crops (section 5, items 2 to 4)

Read this before uploading the settled-head crops and editing the PR body.

## With `gh pr edit --attach`

This needs `gh` 2.99.0 or newer, a repository on GitHub.com or GitHub Enterprise Cloud, and write
access to the repository the PR targets. Without one of them, or when `gh` refuses the upload, use
the fallback below.

1. Save the PR's current body to a file in the folder that holds the crops, and add the
   `### Screenshots` section to that copy. Write each image as `![<alt text>](./<file>.png)`, inside
   the cells of a two-column Before/After table. Only this form is replaced with the uploaded
   address. An `<img src="./<file>.png">` is left as it is and the picture lands at the end of the
   body instead.
2. Upload and update in one command, with one `--attach` per crop (at most 50). Run it from inside
   that folder and name the repository, so the files match the references whichever directory `gh`
   resolves them against:

   ```bash
   cd <folder> && gh pr edit <number> --repo <host>/<base-owner>/<repo> --body-file body.md --attach ./before.png --attach ./after.png
   ```

   A nonzero exit can still have changed the body with the files that did upload, so read the body
   back before running it again.
3. Read the body back with `gh pr view <number> --json body --jq .body`. Every `./<file>.png` must
   now be a `https://<host>/user-attachments/assets/...` address, where the host is `github.com` or
   the Enterprise Cloud tenant's own, with nothing appended at the end.
4. Set the sizes: in the copy you read back, turn each uploaded image into
   `<img width="<w>" height="<h>" alt="<alt text>" src="<address>" />` and run
   `gh pr edit <number> --body-file <file>` again, this time without `--attach`. Use the CSS size,
   which for a scale-2 crop is half the PNG's pixel size (`file <crop>` prints it), and the same size
   for both images of a pair.
5. Check that GitHub serves each one: `gh api --silent <address>` exits 0.

Give paired images descriptive alt text.

## Fallback: the browser

This needs an installed browser MCP and a GitHub tab signed in as the user. Select one that exists,
or open GitHub's login page and pause while the user signs in.

- On the draft PR page, upload the crops through the comment form's "Paste, drop, or click to add
  files" button: the real file input is hidden, so the upload tool needs the visible button.
- The MCP only accepts files inside its workspace roots, so stage the crops under the project first
  (a gitignored scratch directory).
- Wait until the comment editor holds one `<img>` per file with a `user-attachments` URL and no
  "Uploading" placeholder.
- Copy the generated image markup, then clear the editor. Never post the comment.
- Put the images in the body's Before/After tables with `gh pr edit <number> --body-file <file>`.
  GitHub fills `width` and `height` with device pixels, so halve them for a scale-2 crop.
