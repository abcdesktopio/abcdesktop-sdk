# Docs

The Docs module builds and serves the documentation site with either Zensical
or MkDocs. Both engines use the sources and configuration in `src/doc/`.

## Usage

From the abcdesktop-sdk project root:

```sh
make docs-image                     # Build the selected engine image
make docs-image DOCS_PULL=1          # Refresh the base image before building
make docs-build                     # Build the site with Zensical
DOCS_TOOL=mkdocs make docs-build    # Build the site with MkDocs
make docs-serve                     # Open the preview in a terminal
make docs-clean                     # Remove the default sites and caches
make help -- -m docs                # List production and test targets
```

`DOCS_TOOL` selects `zensical` (the default) or `mkdocs`. Sites and caches are
separate under `target/doc/<engine>/`; the generated site is in its `site/`
subdirectory. `DOCS_OUT` overrides the output directory.
The output directory must not be empty or resolve to `/`. Set `DOCS_PULL=1`
on an image, build, or serve command to check for a newer base image; the
default `DOCS_PULL=0` keeps Docker's usual cache behavior.

The preview listens on `127.0.0.1`, using the first available port starting
at `DOCS_PORT` (8000 by default). Its URL is displayed when ready. Previewing
requires `ss`, `curl`, `gnome-terminal`, and a graphical session. Use `Ctrl+C`
in the terminal to stop it.
If the preview does not become ready in time, the command attempts to stop its
container if it is still running. Inspection and stop failures are reported.

`docs-clean` removes `target/doc/`, including custom output directories placed
inside it. Custom output directories outside that tree are not removed.

See the [architecture](architecture.md) and
[tests and reports](tests.md) for details.
