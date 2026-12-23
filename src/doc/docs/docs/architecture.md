# Docs architecture

```mermaid
flowchart LR
    Sources[Markdown and navigation] --> Zensical[Zensical image]
    Sources --> MkDocs[MkDocs image]
    Config[mkdocs.yml] --> Zensical
    Config --> MkDocs
    Zensical --> ZSite[Zensical site and cache]
    MkDocs --> MSite[MkDocs site and cache]
```

The shared configuration is `src/doc/mkdocs.yml`. Markdown pages live in
`src/doc/docs/`, with a directory per module and `.nav.yml` files for navigation.
Both engines support the site's Mermaid diagrams. MkDocs uses the awesome-nav
plugin; Zensical handles the same navigation files.

The image definitions are `src/doc/docker/Dockerfile.zensical` and
`src/doc/docker/Dockerfile.mkdocs`. Their versions can be selected with
`ZENSICAL_VERSION`, `MKDOCS_MATERIAL_VERSION`, and
`MKDOCS_AWESOME_NAV_VERSION`. The Make targets are defined in `src/doc/mk/`.
Both runtimes remove pip during the image build; it is not available for
installing Python packages in the running containers.

The build runs with strict validation and no container network. The preview
runs in a separate terminal. Both mount the configuration and sources
read-only, and mount the selected engine's `site/` and `.cache/` directories
for output. Containers use the caller's UID and GID; the images also define a
non-root user for direct use.
