--- Typst Math - Filter (post-quarto)
--- @module "typst-math"
--- @license MIT
--- @copyright 2026 Mickaël Canouil
--- @author Mickaël Canouil
--- @brief Renders document equations as Typst math for HTML and Typst output.
--- @description When `math: typst` is set, treats the contents of every `$...$`
---   and `$$...$$` as Typst math syntax (not LaTeX). For Typst output it emits the
---   math verbatim so Pandoc's writer does not reinterpret it as LaTeX; for HTML
---   output (Typst >= 0.15) it compiles the math to native MathML. Runs at
---   post-quarto so Quarto's equation numbering and `@eq-` cross-references, which
---   wrap equations in a labelled span, are already in place and left untouched.
---   It also copies the `alt` attribute of an image into its empty description
---   for the writers that read alt text only from the description. Quarto has
---   built its captions from image descriptions by this stage, so the copy
---   cannot become a caption.

local EXTENSION_NAME = 'typst-render'

local log = require(quarto.utils.resolve_path('_vendor/quarto-lua-modules/logging.lua'):gsub('%.lua$', ''))
local meta_mod = require(quarto.utils.resolve_path('_vendor/quarto-lua-modules/metadata.lua'):gsub('%.lua$', ''))
local paths = require(quarto.utils.resolve_path('_vendor/quarto-lua-modules/paths.lua'):gsub('%.lua$', ''))
local imports = require(quarto.utils.resolve_path('_modules/imports.lua'):gsub('%.lua$', ''))
local preamble = require(quarto.utils.resolve_path('_modules/preamble.lua'):gsub('%.lua$', ''))
local typst_cli = require(quarto.utils.resolve_path('_modules/typst-cli.lua'):gsub('%.lua$', ''))
local compat = require(quarto.utils.resolve_path('_modules/compat.lua'):gsub('%.lua$', ''))
local schema = require(quarto.utils.resolve_path('_vendor/quarto-wizard/schema.lua'):gsub('%.lua$', ''))
local check = require(quarto.utils.resolve_path('_vendor/quarto-lua-modules/schema-check.lua'):gsub('%.lua$', ''))

--- A schema that cannot be read is reported by the module as an error and the
--- render carries on.
local checker = check.new(schema, EXTENSION_NAME)

--- Module state
local cache_subdir = nil
local html_mode = false
local typst_mode = false
local css_injected = false

--- Font and package directories, read from global config so equations compile
--- with the same resources as `format: html` blocks.
local font_paths = nil
local package_path = nil

--- Typst code put before every equation, from the `math-preamble` option.
local math_preamble = nil

--- Digest of the local files that `math-preamble` imports, part of the disk
--- cache key so that an edit to one of them recompiles the equations.
local import_digest = ''

--- Compilation root for HTML equations: the `root` option, else the document
--- directory, as for blocks, so relative imports resolve the same way.
local compile_root = '.'

--- In-render cache of compiled math bodies, keyed by Typst source.
local html_cache = {}

--- Whether the filter runs at `pre-ast` (set during Meta pass), where Quarto
--- has not yet turned image descriptions into captions.
local at_pre_ast = false

--- Resolve the Typst binary path.
--- @return string|nil
local function resolve_bin()
  local bin = typst_cli.resolve_bin()
  if not bin then
    log.log_warning(EXTENSION_NAME, 'Typst binary not found. Ensure Quarto >= 1.10.18 is installed.')
  end
  return bin
end

--- Ensure the per-document cache directory exists.
--- @return string|nil Absolute path to the cache directory, or nil on failure
local function ensure_cache_dir()
  if not cache_subdir then
    return nil
  end
  local abs_path = pandoc.path.join({ quarto.project.directory, cache_subdir })
  local ok = pcall(pandoc.system.make_directory, abs_path, true)
  if not ok then
    return nil
  end
  return abs_path
end

--- Inject the equation-numbering layout CSS, once per render.
local function inject_number_css_once()
  if css_injected then
    return
  end
  quarto.doc.include_text(
    'in-header',
    '<style>\n'
    .. '.typst-eq{display:flex;align-items:center;justify-content:center;position:relative;}\n'
    .. '.typst-eq>.typst-eq-number{position:absolute;right:0;}\n'
    -- Inside cross-reference hover previews (tippy popups) the flex/absolute rules
    -- squash the cloned equation; render it in normal flow and drop the number
    -- (the number is the reference itself, so it is redundant in the preview).
    .. '.tippy-content .typst-eq{display:block;}\n'
    .. '.tippy-content .typst-eq>.typst-eq-number{display:none;}\n'
    .. '</style>'
  )
  css_injected = true
end

--- Compile a Typst math expression to HTML and return its `<body>` content.
--- Memoised in-render by the Typst source, and cached on disk by the source plus
--- the content of the files that `math-preamble` imports.
--- @param source string Full Typst source (e.g. "$ x^2 $")
--- @param equation string The equation alone, for the error message
--- @return string|nil Body inner HTML, or nil on failure
local function compile_math_html(source, equation)
  local cached_body = html_cache[source]
  if cached_body ~= nil then
    return cached_body or nil
  end

  local bin = resolve_bin()
  if not bin then
    return nil
  end
  local abs_cache = ensure_cache_dir()
  if not abs_cache then
    return nil
  end
  local hash = pandoc.utils.sha1(source .. '\0' .. import_digest):sub(1, 12)
  local abs_output = pandoc.path.join({ abs_cache, 'typst-math-' .. hash .. '.html' })

  local html = typst_cli.read_file(abs_output)
  if not html then
    local args = { 'compile', '--format', 'html', '--features', 'html', '--root', compile_root }
    if font_paths then
      for _, p in ipairs(font_paths) do
        args[#args + 1] = '--font-path'
        args[#args + 1] = paths.resolve_project_path(p)
      end
    end
    if package_path then
      args[#args + 1] = '--package-path'
      args[#args + 1] = paths.resolve_project_path(package_path)
    end
    args[#args + 1] = '-'
    args[#args + 1] = abs_output
    -- Typst prints its own diagnostic; the error that pandoc.pipe raises
    -- holds only the exit code.
    local ok = pcall(pandoc.pipe, bin, args, source)
    if not ok then
      local message = 'Compilation failed for equation: ' .. equation:gsub('%s*\n%s*', ' ')
      if math_preamble then
        message = message .. ' (the math-preamble is put before every equation, so it may be the cause)'
      end
      log.log_warning(EXTENSION_NAME, message)
      html_cache[source] = false
      return nil
    end
    html = typst_cli.read_file(abs_output)
    if not html then
      log.log_warning(EXTENSION_NAME, 'Compiled math HTML not found: ' .. abs_output)
      return nil
    end
  end
  typst_cli.inject_head_style_once(html)
  local body = typst_cli.extract_body(html)
  html_cache[source] = body or false
  return body
end

--- Put the `math-preamble` before an equation.
--- @param equation string Typst equation, with its `$` delimiters
--- @return string Typst source
local function with_preamble(equation)
  if not math_preamble then
    return equation
  end
  return math_preamble .. '\n' .. equation
end

--- Replace a Math element rendered for HTML output with native MathML.
--- @param m pandoc.Math
--- @return pandoc.Inline|nil
local function render_html_math(m)
  if m.mathtype == 'InlineMath' then
    local equation = '$' .. m.text .. '$'
    local body = compile_math_html(with_preamble(equation), equation)
    if not body then
      return nil
    end
    return pandoc.RawInline('html', typst_cli.strip_paragraph(body))
  end

  -- Display math: strip the equation number Quarto appended. The form depends on
  -- the html-math-method: \tag{N} for mathjax/katex, \qquad(N) for mathml/plain.
  -- All numbers are stripped so none leak into the Typst source; a single-number
  -- span is rendered (a multi-line aligned block with several numbers shows only
  -- the first, which the single-equation common case never hits).
  local number = m.text:match('\\tag%{(%d+)%}') or m.text:match('\\qquad%((%d+)%)')
  local cleaned = m.text:gsub('\\tag%{%d+%}', ''):gsub('\\qquad%((%d+)%)', '')
  local equation = '$ ' .. cleaned .. ' $'
  local body = compile_math_html(with_preamble(equation), equation)
  if not body then
    return nil
  end
  if number then
    inject_number_css_once()
    return pandoc.RawInline(
      'html',
      '<span class="typst-eq">' .. body
      .. '<span class="typst-eq-number">(' .. number .. ')</span></span>'
    )
  end
  return pandoc.RawInline('html', body)
end

--- Process a Math element.
--- @param m pandoc.Math
--- @return pandoc.Inline|nil
local function process_math(m)
  if typst_mode then
    -- Emit Typst math verbatim so Pandoc's writer does not treat it as LaTeX.
    -- Display math sits inside Quarto's #math.equation([...]) wrapper, where a
    -- $...$ equation is the valid markup-mode form.
    local equation = '$' .. m.text .. '$'
    if not math_preamble then
      return pandoc.RawInline('typst', equation)
    end
    -- Scoped so that `#let` and `#set` stay inside the equation.
    return pandoc.RawInline('typst', '#[' .. math_preamble .. '\n' .. equation .. ']')
  end

  if html_mode then
    return render_html_math(m)
  end

  return nil
end

--- Read configuration and decide whether the takeover is active.
--- @param meta pandoc.Meta
--- @return pandoc.Meta
local function configure(meta)
  -- Reset per-document state: Quarto may reuse the Lua state across documents in
  -- a batch render, so a document that does not opt in must not inherit a prior
  -- document's mode, fonts, or cached equations.
  html_mode = false
  typst_mode = false
  font_paths = nil
  package_path = nil
  css_injected = false
  html_cache = {}
  math_preamble = nil
  import_digest = ''
  compile_root = '.'
  typst_cli.reset_read_cache()
  typst_cli.reset_head_injection()
  cache_subdir = typst_cli.doc_cache_subdir()
  -- Quarto removes `quarto_pandoc_reader_opts` from the metadata when it
  -- captures its reader options, so the key is only present at `pre-ast`.
  at_pre_ast = meta['quarto_pandoc_reader_opts'] ~= nil

  local ext_config = meta_mod.get_extension_config(meta, EXTENSION_NAME) or meta['typst-render']
  local math_opt = ext_config and ext_config['math'] and pandoc.utils.stringify(ext_config['math'])
  if math_opt ~= 'typst' then
    return meta
  end

  -- Resolve the same font/package directories the render filter uses, so equations
  -- compiled here match `format: html` blocks. (input is not applied: equations
  -- do not read sys.inputs.)
  if ext_config['font-path'] ~= nil then
    local raw = ext_config['font-path']
    if pandoc.utils.type(raw) == 'List' then
      font_paths = {}
      for _, v in ipairs(raw) do
        font_paths[#font_paths + 1] = pandoc.utils.stringify(v)
      end
    else
      font_paths = { pandoc.utils.stringify(raw) }
    end
  end
  if ext_config['package-path'] ~= nil then
    package_path = pandoc.utils.stringify(ext_config['package-path'])
  end
  compile_root = typst_cli.resolve_root(ext_config['root'] and pandoc.utils.stringify(ext_config['root']))
  -- Only HTML output that can run Typst HTML export gets the MathML takeover;
  -- on an older Typst, leave Quarto's renderer in place. Typst output always
  -- passes through (no Typst CLI needed).
  if compat.is_output('typst') then
    typst_mode = true
  elseif compat.is_output('html') then
    if typst_cli.supports_html(typst_cli.resolve_bin()) then
      html_mode = true
    else
      log.log_warning(EXTENSION_NAME, '\'math: typst\' requires Typst >= 0.15 for HTML output.')
    end
  end

  if not (typst_mode or html_mode) then
    return meta
  end

  local resolved = preamble.resolve(preamble.read_meta(ext_config['math-preamble'], 'math-preamble'))
  if resolved then
    -- A blank line inside inline content starts a paragraph, and a line break
    -- right after `#[` renders as a space, so blank lines collapse and both
    -- ends are trimmed.
    local trimmed = resolved:gsub('\n%s*\n+', '\n'):gsub('^%s+', ''):gsub('%s+$', '')
    math_preamble = trimmed ~= '' and trimmed or nil
  end
  if math_preamble and html_mode then
    import_digest = pandoc.utils.sha1(imports.collect(math_preamble, compile_root, compile_root, {}))
  end

  return meta
end

--- Pandoc 3.13 writers that write the image description as alt text and
--- ignore the `alt` attribute. JATS is matched with Quarto's helper, which
--- covers its variants. The PowerPoint writer is left out: it shows the
--- description as a visible caption.
local DESCRIPTION_ALT_WRITERS = {
  asciidoc = true,
  asciidoc_legacy = true,
  asciidoctor = true,
  docbook = true,
  docbook4 = true,
  docbook5 = true,
  dokuwiki = true,
  man = true,
  mediawiki = true,
  ms = true,
  rst = true,
  texinfo = true,
  textile = true,
}

--- Copy the `alt` attribute of an image into its empty description.
--- @param img pandoc.Image
--- @return pandoc.Image|nil
local function copy_alt_to_description(img)
  if at_pre_ast or not (DESCRIPTION_ALT_WRITERS[FORMAT] or compat.is_output('jats')) then
    return nil
  end
  local alt = img.attributes['alt']
  if #img.caption > 0 or not alt or alt == '' then
    return nil
  end
  img.caption = pandoc.Inlines(alt)
  return img
end

-- `typst-render.lua` says what is needed.
if compat.has_broken_path_join() then
  return {}
end

return check.guard(checker, {
  { Meta = configure },
  { Math = process_math },
  { Image = copy_alt_to_description },
})
