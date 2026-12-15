local builtin = require('telescope.builtin')

-- Only files tracked by git
vim.keymap.set('n', '<C-p>', builtin.git_files, { desc = 'Find Git-tracked files' })

-- All project files
vim.keymap.set('n', '<leader>pf', builtin.find_files, { desc = 'Find project files' })

-- Search project
vim.keymap.set('n', '<leader>ps', function()
	builtin.grep_string({ search = vim.fn.input("Grep > ") });
end, { desc = 'Search project for a string' })

-- Open help_tags
vim.keymap.set('n', '<leader>vh', builtin.help_tags, { desc = 'Find Neovim help tags' })
