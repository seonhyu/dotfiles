-- NFC Utility functions for Korean filename handling
-- NFD (macOS) → NFC normalization

local M = {}

-- Batch normalize NFD → NFC
function M.normalize_batch_nfd_to_nfc(texts)
  if not texts or #texts == 0 then
    return texts
  end

  -- Pass argv and stdin directly: on Windows a shell string would go through cmd.exe,
  -- and Python's default stdio encoding is not UTF-8.
  local script = 'import sys, unicodedata; '
    .. "sys.stdout.buffer.write(unicodedata.normalize('NFC', sys.stdin.buffer.read().decode('utf-8')).encode('utf-8'))"
  local ok, result = pcall(function()
    return vim.system({ 'python3', '-c', script }, { stdin = table.concat(texts, '\n') }):wait()
  end)
  if not ok or result.code ~= 0 then
    return texts
  end

  local results = vim.split(result.stdout, '\n', { plain = true })

  if #results ~= #texts then
    return texts
  end

  return results
end

-- Get normalized file list (using fd, respects .gitignore)
function M.get_normalized_files(opts)
  opts = opts or {}
  local cwd = opts.cwd or vim.fn.getcwd()

  -- Avoid io.popen: on Windows it always uses cmd.exe, even when started from Git Bash.
  local cmd = { 'fd', '--type', 'f', '--hidden', '--exclude', '.git', '--color', 'never', '--path-separator', '/' }
  if opts.max_depth then
    vim.list_extend(cmd, { '--max-depth', tostring(opts.max_depth) })
  end

  local ok, result = pcall(function()
    return vim.system(cmd, { cwd = cwd }):wait()
  end)
  if not ok then
    vim.notify('Failed to run fd: ' .. tostring(result), vim.log.levels.ERROR)
    return {}
  end

  local relative_paths = vim.split(result.stdout, '\r?\n', { trimempty = true })
  -- fd can exit non-zero with partial results (e.g. unreadable directories).
  if result.code ~= 0 and #relative_paths == 0 then
    vim.notify('fd failed: ' .. vim.trim(result.stderr), vim.log.levels.ERROR)
    return {}
  end

  local normalized_paths = M.normalize_batch_nfd_to_nfc(relative_paths)

  local files = {}
  local root = cwd:gsub('[/\\]+$', '')
  for i, path in ipairs(relative_paths) do
    table.insert(files, {
      path = root .. '/' .. path,
      display = normalized_paths[i],
      ordinal = normalized_paths[i],
    })
  end

  return files
end

-- Telescope find_files with NFD fix
function M.find_files_nfc(opts)
  opts = opts or {}
  local pickers = require('telescope.pickers')
  local finders = require('telescope.finders')
  local sorters = require('telescope.sorters')
  local actions = require('telescope.actions')
  local action_state = require('telescope.actions.state')

  local files = M.get_normalized_files(opts)

  pickers
    .new(opts, {
      prompt_title = 'Find Files (Korean NFD Fixed)',
      finder = finders.new_table({
        results = files,
        entry_maker = function(entry)
          return {
            value = entry.path,
            display = entry.display,
            ordinal = entry.ordinal,
            path = entry.path,
          }
        end,
      }),
      sorter = sorters.get_generic_fuzzy_sorter(opts),
      attach_mappings = function(prompt_bufnr, map)
        actions.select_default:replace(function()
          actions.close(prompt_bufnr)
          local selection = action_state.get_selected_entry()
          if selection then
            vim.cmd('edit ' .. vim.fn.fnameescape(selection.path))
          end
        end)

        return true
      end,
    })
    :find()
end

return M
