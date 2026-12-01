local M = {}

local prompt_dir = vim.fn.stdpath("config") .. "/prompts/codecompanion"

local function agent_sources()
  local cwd = vim.fn.getcwd()
  local project_root = vim.fs.root(cwd, ".git") or cwd
  local copilot_home = vim.fn.expand((vim.env.COPILOT_HOME or "~/.copilot") .. "/agents")
  local claude_home = vim.fn.expand((vim.env.CLAUDE_CONFIG_DIR or "~/.claude") .. "/agents")

  return {
    {
      label = "Copilot",
      prefix = "copilot",
      directories = {
        project_root .. "/.github/agents",
        project_root .. "/.copilot/agents",
        copilot_home,
      },
    },
    {
      label = "Claude",
      prefix = "claude",
      directories = {
        claude_home,
        project_root .. "/.claude/agents",
      },
    },
  }
end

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

local function agent_files(directory)
  if vim.fn.isdirectory(directory) ~= 1 then
    return {}
  end

  return vim.fn.globpath(directory, "**/*.md", false, true)
end

local function agent_id(path, directory, prefix)
  local relative_path = path:sub(#directory + 2):gsub("\\", "/")
  local id = relative_path:gsub("%.agent%.md$", ""):gsub("%.md$", ""):gsub("/", "--")

  return (prefix .. "-" .. id):lower():gsub("[^%w_-]", "-"):gsub("%-+", "-")
end

-- Agent files become prompts; CodeCompanion's configured adapter and tools remain authoritative.
local function add_agent_prompts(library)
  local yaml = require("codecompanion.utils.yaml")

  for _, source in ipairs(agent_sources()) do
    for _, configured_directory in ipairs(source.directories) do
      local directory = vim.fs.normalize(configured_directory)

      for _, path in ipairs(agent_files(directory)) do
        local content = read_file(path):gsub("\r\n", "\n")
        local frontmatter, instructions = content:match("^%-%-%-\n(.-)\n%-%-%-[ \t]*\n?(.*)$")

        if not frontmatter then
          vim.notify("Skipping agent without YAML frontmatter: " .. path, vim.log.levels.WARN)
        else
          local ok, metadata = pcall(yaml.decode, frontmatter)
          if not ok or type(metadata) ~= "table" then
            vim.notify("Could not parse agent frontmatter: " .. path, vim.log.levels.WARN)
          else
            instructions = vim.trim(instructions)
            local id = agent_id(path, directory, source.prefix)
            local name = type(metadata.name) == "string" and vim.trim(metadata.name) or id
            local description = type(metadata.description) == "string" and vim.trim(metadata.description)
              or "Imported " .. source.label .. " agent instructions"

            if instructions == "" then
              vim.notify("Skipping agent with no instructions: " .. path, vim.log.levels.WARN)
            else
              library[source.label .. " agent: " .. id] = {
                interaction = "chat",
                description = description,
                opts = {
                  alias = id,
                  is_slash_cmd = true,
                },
                prompts = {
                  {
                    role = "system",
                    content = ("Follow the %s agent instructions:\n\n%s"):format(name, instructions),
                  },
                },
              }
            end
          end
        end
      end
    end
  end
end

function M.load()
  local library = {}

  for _, p in ipairs(prompts) do
    local path = prompt_dir .. "/" .. p.file

    library[p.title] = {
      interaction = "chat",
      description = p.description,
      opts = {
        alias = p.alias,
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
    skills = {
      "knowledge-curator",
    },
    tools = {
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
Curate durable knowledge from the work completed in this conversation.
Read and follow the knowledge-curator skill, and use the knowledge_base tool for the archive.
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

  add_agent_prompts(library)

  return library
end

return M
