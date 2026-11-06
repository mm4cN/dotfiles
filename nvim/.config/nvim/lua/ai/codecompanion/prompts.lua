local M = {}

local prompt_dir = vim.fn.stdpath("config") .. "/prompts/codecompanion"

local prompts = {
  {
    file = "cpp-conan.md",
    alias = "cpp-conan",
    title = "Agent: C++ / Conan",
    description = "C++17/20/23, CMake, Conan 2, tests, refactor, build errors",
  },
  {
    file = "rust.md",
    alias = "rust",
    title = "Agent: Rust",
    description = "Rust, Cargo, FFI, async, borrow checker issues",
  },
  {
    file = "gitlab-ci.md",
    alias = "gitlab-ci",
    title = "Agent: GitLab CI",
    description = "GitLab CI, runners, Docker, Conan cache, artifacts",
  },
  {
    file = "nvim-plugin.md",
    alias = "nvim-plugin",
    title = "Agent: Neovim plugin",
    description = "Lua, lazy.nvim, Telescope, DAP, plugin architecture",
  },
}

local function read_file(path)
  local lines = vim.fn.readfile(path)
  return table.concat(lines, "\n")
end

function M.load()
  local library = {}

  for _, p in ipairs(prompts) do
    local path = prompt_dir .. "/" .. p.file

    library[p.title] = {
      strategy = "chat",
      description = p.description,
      opts = {
        short_name = p.alias,
        auto_submit = false,
      },
      prompts = {
        {
          role = "system",
          content = function()
            return read_file(path)
          end,
        },
        {
          role = "user",
          content = [[
Use the current project and current buffer as context.

Start by briefly stating:
1. what you think the task is,
2. what files or commands you need,
3. what you will change or verify.

Prefer small, safe changes.
Use tools when available.
Do not invent project facts.
]],
        },
      },
    }
  end

  library["Learn"] = {
    interaction = "chat",
    description = "Curate durable knowledge from the current work",
    opts = {
      alias = "learn",
      auto_submit = true,
      is_slash_cmd = true,
    },
    tools = {
      "agent_skills",
      "knowledge_base",
      "file_search",
      "grep_search",
      "read_file",
      "run_command",
    },
    prompts = {
      {
        role = "user",
        content = [[
#{skill:knowledge-curator}

Curate durable knowledge from the work completed in this conversation.
Follow the loaded skill and use the knowledge_base tool for the archive.
Do not load unrelated knowledge and do not write outside ~/.ai-knowledge.
]],
      },
    },
  }

  library["Recall knowledge"] = {
    interaction = "chat",
    description = "Answer a question only from the opt-in knowledge base",
    opts = {
      alias = "recall",
      auto_submit = false,
      is_slash_cmd = true,
    },
    tools = {
      "knowledge_base",
    },
    prompts = {
      {
        role = "user",
        content = [[
Answer the question below using only the opt-in knowledge base.
Inspect its index first, then read only the relevant entries.
Do not search or read the project repository unless I explicitly ask you to.
Name the knowledge entries used. If the archive does not contain the answer, say so.

Question: ]],
      },
    },
  }

  return library
end

return M
