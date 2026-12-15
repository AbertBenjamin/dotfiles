vim.pack.add({
  "https://github.com/sindrets/diffview.nvim",
})

require("diffview").setup({
  enhanced_diff_hl = true,
  view = {
    -- Vertikal split matcher codediff, saa git-diff foeles likt uansett vei inn.
    default = { layout = "diff2_horizontal" },
    merge_tool = { layout = "diff3_mixed", disable_diagnostics = true },
  },
})

-- <leader>g er ledig; gitsigns bruker gp / g; / g, for hunk-nivaa.
vim.keymap.set("n", "<leader>gd", "<cmd>DiffviewOpen<CR>", { desc = "Git diff: working tree" })
vim.keymap.set("n", "<leader>gm", "<cmd>DiffviewOpen origin/master...HEAD<CR>", { desc = "Git diff: branch vs master" })
vim.keymap.set("n", "<leader>gh", "<cmd>DiffviewFileHistory %<CR>", { desc = "Git history: this file" })
vim.keymap.set("n", "<leader>gH", "<cmd>DiffviewFileHistory<CR>", { desc = "Git history: repo" })
vim.keymap.set("n", "<leader>gq", "<cmd>DiffviewClose<CR>", { desc = "Git diff: close" })
