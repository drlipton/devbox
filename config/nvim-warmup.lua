-- Build-time warmup: let vim.pack, treesitter and mason finish their first-run installs.
local data = vim.fn.stdpath("data")
local function count(glob) return #vim.fn.glob(data .. glob, false, true) end
vim.wait(900000, function()
  return count("/site/parser/*.so") >= 12 and count("/mason/packages/*") >= 7
end, 3000)
vim.wait(20000, function() return false end, 1000)
