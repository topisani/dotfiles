# Rendered markdown ┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈┈
#
# Draws bullets, checkboxes, quotes, tables, rules and code blocks nicely, on
# top of the tree-sitter highlighting. Lines with a selection show their raw
# text. Glyphs are always as wide as the text they replace, so nothing moves
# sideways when a line switches between raw and rendered.

declare-option -docstring 'maximum text width when rendering markdown' int markdown_width 100

declare-option -hidden range-specs markdown_faces
declare-option -hidden range-specs markdown_glyphs
declare-option -hidden str markdown_render_key

define-command -hidden -override markdown-render-update %{
  evaluate-commands %sh{
    # Only the lines holding selections matter, not the columns
    lines=$(printf '%s' "$kak_selections_desc" | sed 's/\.[0-9]*//g')
    key="$kak_timestamp $kak_window_range $kak_opt_markdown_width $lines"
    [ "$key" = "$kak_opt_markdown_render_key" ] && exit
    printf "set-option window markdown_render_key '%s'\n" "$key"

    echo "evaluate-commands -draft %{
      execute-keys '%'
      echo -to-file '$kak_response_fifo' -- %val{selection}
    }" > "$kak_command_fifo"
    "$kak_config/scripts/markdown-render" "$kak_timestamp" "$kak_window_range" \
      "$kak_opt_markdown_width" "$kak_opt_tabstop" "$lines" < "$kak_response_fifo"
  }
}

define-command -override markdown-render-enable -docstring 'render markdown in this window' %{
  add-highlighter -override window/markdown-faces ranges markdown_faces
  add-highlighter -override window/markdown-glyphs replace-ranges markdown_glyphs
  set-option window markdown_render_key ''
  remove-hooks window markdown-render
  hook -group markdown-render window NormalIdle .* markdown-render-update
  hook -group markdown-render window InsertIdle .* markdown-render-update
  hook -group markdown-render window WinResize .* markdown-render-update
  markdown-render-update
}

define-command -override markdown-render-disable -docstring 'show raw markdown in this window' %{
  remove-hooks window markdown-render
  try %{ remove-highlighter window/markdown-faces }
  try %{ remove-highlighter window/markdown-glyphs }
}

define-command -override markdown-render-toggle -docstring 'toggle markdown rendering in this window' %{
  try %{
    remove-highlighter window/markdown-glyphs
    markdown-render-disable
  } catch %{
    markdown-render-enable
  }
}

filetype-hook markdown %{
  add-highlighter -override window/markdown-wrap wrap -word -indent -width %opt{markdown_width}
  markdown-render-enable
  map window filetype r ': markdown-render-toggle<ret>' -docstring 'toggle markdown rendering'

  hook -once -always window WinSetOption filetype=.* %{
    markdown-render-disable
    try %{ remove-highlighter window/markdown-wrap }
    unmap window filetype r
  }
}
