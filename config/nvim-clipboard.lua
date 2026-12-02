-- Yank goes to the real browser (e.g. Windows) clipboard via the clipbridge extension.
-- Loaded from plugin/, i.e. after init.lua, so it overrides any OSC 52 setup in options.lua.
-- Reading the browser clipboard needs HTTPS/localhost plus a permission grant, and the browser
-- shows an error otherwise. So `p` pastes nvim's own last yank by default; paste from Windows
-- with Ctrl+Shift+V. Set CLIPBRIDGE_READ=1 (in .env/compose) to let `p` read the browser clipboard.
if vim.fn.executable("clipc") == 1 and vim.fn.executable("clipp") == 1 then
  local last = { {}, "v" }
  local function copy(lines, regtype)
    last = { lines, regtype }
    vim.fn.system("clipc", table.concat(lines, "\n"))
  end
  local function paste_local() return last end
  local function paste_browser()
    local out = vim.fn.system("clipp")
    return { vim.split(out, "\n", { plain = true }), "v" }
  end
  local paste = vim.env.CLIPBRIDGE_READ == "1" and paste_browser or paste_local
  vim.g.clipboard = {
    name = "clipbridge",
    copy = { ["+"] = copy, ["*"] = copy },
    paste = { ["+"] = paste, ["*"] = paste },
  }
  vim.o.clipboard = "unnamedplus"
end
