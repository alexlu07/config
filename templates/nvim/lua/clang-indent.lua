-- Use clang-format's resolved style for C/C++ indentation while typing.
-- cindent handles incomplete code without running a formatter on every keypress.
local M = {}

function M.apply(buf)
  if not vim.api.nvim_buf_is_valid(buf) then return end
  local bo = vim.bo[buf]
  if bo.filetype ~= 'c' and bo.filetype ~= 'cpp' then return end
  bo.indentexpr = ''
  bo.cindent = true
  local filename = vim.api.nvim_buf_get_name(buf)
  if filename == '' or vim.fn.executable('clang-format') == 0 then return end

  local result = vim.system({
    'clang-format', '--style=file', '--dump-config', '--assume-filename=' .. filename,
  }, { text = true }):wait(1500)
  if result.code ~= 0 then
    vim.notify('Cannot load clang-format indentation: ' .. (result.stderr or ''), vim.log.levels.WARN)
    return
  end

  -- Only read scalar keys from the resolved YAML; clang-format handles presets,
  -- parent configuration inheritance, and language sections for us.
  local style = {}
  for key, value in result.stdout:gmatch('\n?([%w_]+):[ \t]*([^\r\n]+)') do
    style[key] = vim.trim(value):gsub("^'(.*)'$", '%1')
  end
  local width = tonumber(style.IndentWidth)
  if not width or width < 1 then return end
  bo.shiftwidth = width
  bo.softtabstop = -1
  bo.tabstop = math.max(1, tonumber(style.TabWidth) or width)
  bo.expandtab = style.UseTab == 'Never'

  local offset = tonumber(style.AccessModifierOffset) or -width
  local options = {
    N = style.NamespaceIndentation == 'All' and '0' or '-s',
    [':'] = style.IndentCaseLabels == 'true' and 's' or '0',
    g = tostring(math.max(0, width + offset)),
    h = tostring(-offset),
    ['+'] = style.ContinuationIndentWidth or tostring(width),
  }
  -- Native cindent has no equivalent for NamespaceIndentation: Inner or for
  -- every clang-format alignment rule; All and None are supported directly.
  local cino = {}
  for _, option in ipairs(vim.split(bo.cinoptions, ',', { trimempty = true })) do
    if not options[option:sub(1, 1)] then cino[#cino + 1] = option end
  end
  for key, value in pairs(options) do cino[#cino + 1] = key .. value end
  bo.cinoptions = table.concat(cino, ',')
end

local group = vim.api.nvim_create_augroup('ClangFormatTypingIndent', { clear = true })
vim.api.nvim_create_autocmd('FileType', {
  group = group,
  pattern = { 'c', 'cpp' },
  callback = function(args) M.apply(args.buf) end,
})
vim.api.nvim_create_autocmd('BufFilePost', {
  group = group,
  callback = function(args) M.apply(args.buf) end,
})
vim.api.nvim_create_autocmd('BufWritePost', {
  group = group,
  pattern = { '.clang-format', '_clang-format' },
  callback = function()
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      if vim.api.nvim_buf_is_loaded(buf) then M.apply(buf) end
    end
  end,
})
return M
