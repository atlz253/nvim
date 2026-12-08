local M = {}
local api = vim.api
local highlights = api.nvim_create_namespace("GitChangesDiff")
local comparisons = {}

local function file_lines(text)
  return text == "" and {} or vim.split((text:gsub("\n$", "")), "\n", { plain = true })
end

local function binary(text)
  return text:find("\0", 1, true) ~= nil
end

local function align(old, new)
  local old_binary, new_binary = binary(old), binary(new)
  if old_binary and new_binary then
    return {
      {
        old = "Двоичный файл",
        new = "Двоичный файл",
        changed = old ~= new,
      },
    }
  end
  old = old_binary and "Двоичный файл\n" or old
  new = new_binary and "Двоичный файл\n" or new
  local left, right = file_lines(old), file_lines(new)
  local rows, i, j = {}, 1, 1
  for _, hunk in
    ipairs(vim.text.diff(old, new, { result_type = "indices", algorithm = "histogram" }))
  do
    local a, removed, b, added = unpack(hunk)
    local first_old = removed == 0 and a + 1 or a
    local first_new = added == 0 and b + 1 or b
    while i < first_old do
      rows[#rows + 1] = { old = left[i], new = right[j] }
      i, j = i + 1, j + 1
    end
    for offset = 0, math.max(removed, added) - 1 do
      rows[#rows + 1] = {
        old = offset < removed and left[first_old + offset] or nil,
        new = offset < added and right[first_new + offset] or nil,
        changed = true,
      }
    end
    i, j = first_old + removed, first_new + added
  end
  while i <= #left do
    rows[#rows + 1] = { old = left[i], new = right[j] }
    i, j = i + 1, j + 1
  end
  return rows
end

-- Wrap each version in its own column. Skip composing characters when measuring
-- the chunks so accents stay attached to the preceding character.
local function wrap(text, width)
  local display = vim.fn.strtrans(text or "")
  if vim.fn.strdisplaywidth(display) <= width then
    return { display }
  end
  if not display:find("[\128-\255]") then
    local parts = {}
    for offset = 1, #display, width do
      parts[#parts + 1] = display:sub(offset, offset + width - 1)
    end
    return parts
  end
  local parts, offset = {}, 0
  local length = vim.fn.strchars(display, true)
  while offset < length do
    local count = math.min(width, length - offset)
    local part = vim.fn.strcharpart(display, offset, count, true)
    while count > 1 and vim.fn.strdisplaywidth(part) > width do
      count = count - 1
      part = vim.fn.strcharpart(display, offset, count, true)
    end
    parts[#parts + 1] = part
    offset = offset + count
  end
  return parts
end

function M.set(buf, old, new, old_label, new_label)
  if not comparisons[buf] then
    api.nvim_create_autocmd("BufWipeout", {
      buffer = buf,
      once = true,
      callback = function()
        comparisons[buf] = nil
      end,
    })
  end
  comparisons[buf] = {
    header = { old = old_label, new = new_label },
    rows = align(old, new),
  }
end

function M.render(buf)
  local comparison = comparisons[buf]
  if not comparison then
    return
  end
  local width
  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    local available = api.nvim_win_get_width(win) - vim.fn.getwininfo(win)[1].textoff
    width = math.min(width or available, available)
  end
  if not width or width == comparison.width then
    return
  end
  comparison.width = width

  local separator = " │ "
  local columns = width - vim.fn.strdisplaywidth(separator)
  local left_width = math.max(2, math.floor(columns / 2))
  local right_width = math.max(2, columns - left_width)
  local lines, marks = {}, {}
  local function append(row, header)
    local left, right = wrap(row.old, left_width), wrap(row.new, right_width)
    for i = 1, math.max(#left, #right) do
      local a, b = left[i] or "", right[i] or ""
      local padded = a .. string.rep(" ", left_width - vim.fn.strdisplaywidth(a))
      lines[#lines + 1] = padded
        .. separator
        .. b
        .. string.rep(" ", right_width - vim.fn.strdisplaywidth(b))
      if header or row.changed then
        marks[#marks + 1] = {
          row = #lines - 1,
          left_end = #padded,
          right_start = #padded + #separator,
          right_end = #lines[#lines],
          left_hl = header and "Title" or left[i] and row.old and "DiffDelete",
          right_hl = header and "Title" or right[i] and row.new and "DiffAdd",
        }
      end
    end
  end
  append(comparison.header, true)
  for _, row in ipairs(comparison.rows) do
    append(row)
  end

  vim.bo[buf].modifiable = true
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  api.nvim_buf_clear_namespace(buf, highlights, 0, -1)
  for _, mark in ipairs(marks) do
    if mark.left_hl then
      api.nvim_buf_set_extmark(buf, highlights, mark.row, 0, {
        end_col = mark.left_end,
        hl_group = mark.left_hl,
      })
    end
    if mark.right_hl then
      api.nvim_buf_set_extmark(buf, highlights, mark.row, mark.right_start, {
        end_col = mark.right_end,
        hl_group = mark.right_hl,
      })
    end
  end
end

return M
