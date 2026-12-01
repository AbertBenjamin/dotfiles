vim.pack.add({
  "https://github.com/nvim-mini/mini.icons",
  "https://github.com/A7Lavinraj/fyler.nvim",
})

-- The only entry in a directory, if it is a directory itself
local function only_subdir(path)
  local only
  for name, type in vim.fs.dir(path) do
    if name ~= ".DS_Store" then
      if only or type ~= "directory" then return nil end
      only = vim.fs.joinpath(path, name)
    end
  end
  return only
end

-- Opening a directory also opens every directory below it that is the only
-- entry of its parent, so deep Kotlin/Java packages open in one step
local function select(finder, args)
  local node = require("fyler.finder").parse_cursor_line(finder)
  if not (node and node.type == "directory") then return finder:select(args) end
  local libpath = require("fyler.lib.path")
  if finder.state.meta[libpath.to_key(node.path)] then return finder:select(args) end

  local path = node.path
  while path do
    finder.state:toggle(path, true)
    path = only_subdir(path)
  end
  finder:refresh({ recursive = true })
end

require("fyler").setup({
  kind = "split_left_most",
  mappings = {
    n = {
      ["<CR>"] = { action = select, args = { pick = true }, desc = "Open" },
      ["<2-LeftMouse>"] = { action = select, args = { pick = true }, desc = "Open" },
    },
  },
  integrations = { icon = "mini_icons" },
  ui = {
    indent_guides = true,
    hidden_items = { switches = {} },
  },
  extensions = {
    git = { enabled = true },
    trash = { enabled = true },
  },
})
