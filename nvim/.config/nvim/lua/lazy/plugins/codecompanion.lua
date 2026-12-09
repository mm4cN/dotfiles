local function copilot()
  return {
    name = "copilot",
    model = "claude-sonnet-5.5",
  }
end

local function skill_dirs()
  local dirs = {
    vim.fn.stdpath("data") .. "/agent-skills",
    "~/.config/codecompanion/skills",
  }

  local cwd = vim.fs.normalize(vim.fn.getcwd())
  local root = vim.fs.root(cwd, ".git") or cwd
  local levels = {}
  for dir in vim.fs.parents(cwd .. "/x") do
    table.insert(levels, 1, dir)
    if dir == root then
      break
    end
  end

  for _, level in ipairs(levels) do
    for _, sub in ipairs({
      ".agents/skills",
      ".github/skills",
      ".copilot/skills",
      ".codex/skills",
      ".claude/skills",
      ".codecompanion/skills",
      ".skills",
    }) do
      table.insert(dirs, level .. "/" .. sub)
    end
  end

  local seen, unique = {}, {}
  for i = #dirs, 1, -1 do
    local dir = vim.fs.abspath(vim.fs.normalize(dirs[i]))
    if not seen[dir] then
      seen[dir] = true
      table.insert(unique, 1, dir)
    end
  end
  return unique
end

local function refresh_skill_dirs()
  require("codecompanion.config").skills.dirs = skill_dirs()
end

local function all_skill_names()
  refresh_skill_dirs()
  return vim.tbl_map(function(skill)
    return skill.name
  end, require("codecompanion.skills").list())
end

return {
  {
    "olimorris/codecompanion.nvim",
    version = "^20.4.0",
    event = "VeryLazy",

    dependencies = {
      "nvim-lua/plenary.nvim",
      "nvim-treesitter/nvim-treesitter",
      "ravitemer/codecompanion-history.nvim",
      {
        "bahaaza/mcphub.nvim",
        name = "mcphub.nvim",
      },
      "j-hui/fidget.nvim",
    },

    opts = function()
      return {
        interactions = {
          chat = {
            adapter = copilot(),

            roles = {
              user = "mm4cn",
            },

            tools = {
              file_search = {
                opts = {
                  max_results = 500,
                },
              },

              grep_search = {
                opts = {
                  max_results = 100,
                  respect_gitignore = true,
                  require_approval_before = false,
                },
              },

              read_file = {
                opts = {
                  require_approval_before = false,
                },
              },

              get_changed_files = {
                opts = {
                  max_lines = 1000,
                },
              },

              get_diagnostics = {},

              dispatch_subagents = {
                description = "Delegate tasks to specialized subagents",
                path = "ai.codecompanion.tools.dispatch_subagents",
                opts = {
                  require_approval_before = true,
                  require_cmd_approval = true,
                  protect = true,
                  judge = false,

                  max_concurrent = 3,
                  timeout = 600000,
                },
              },

              knowledge_base = {
                description =
                    "Read or save the opt-in knowledge archive. When answering from it, inspect the index first, "
                    .. "read only relevant entries, name their paths, and do not search project files unless explicitly asked.",
                path = "ai.codecompanion.tools.knowledge_base",
                opts = {
                  root = "~/.ai-knowledge",
                  protect = true,
                  require_approval_before = function(tool)
                    return tool.args.operation == "save"
                  end,
                },
              },

              run_command = {
                opts = {
                  protect = false,
                  require_approval_before = true,
                  require_cmd_approval = true,
                  judge = false,
                  timeout = 300000,
                },
              },

              opts = {
                default_tools = {
                  "file_search",
                  "grep_search",
                  "read_file",
                  "get_changed_files",
                  "get_diagnostics",
                  "run_command",
                  "dispatch_subagents",
                },

                notify_on_approval = true,
              },
            },
          },

          inline = {
            adapter = copilot(),
          },

          cmd = {
            adapter = copilot(),
          },
        },

        rules = {
          default = {
            description = "Default rules applicable for project",
            files = {
              ".rules",
              ".github/copilot-instructions.md",
              "AGENT.md",
              "AGENTS.md",
              { path = "CLAUDE.md",           parser = "claude" },
              { path = "CLAUDE.local.md",     parser = "claude" },
              { path = "~/.claude/CLAUDE.md", parser = "claude" },
            },
          },

          opts = {
            -- v20 sends the `default` rules with every inline prompt; keep
            -- inline rule-free as before.
            inline = {
              autoload = {},
            },
          },
        },

        skills = {
          dirs = skill_dirs(),

          opts = {
            chat = {
              autoload = all_skill_names,
            },
          },
        },

        extensions = {
          mcphub = {
            callback = "mcphub.extensions.codecompanion",
            opts = {
              make_vars = false,
              make_tools = true,
              make_slash_commands = true,
              show_result_in_chat = true,
              show_server_tools_in_chat = true,
              add_mcp_prefix_to_tool_names = false,
            },
          },

          history = {
            enabled = true,

            opts = {
              keymap = "gh",
              save_chat_keymap = "sc",
              auto_save = true,
              expiration_days = 0,
              picker = "telescope",
              auto_generate_title = true,
              continue_last_chat = false,
              delete_on_clearing_chat = false,
              dir_to_save = vim.fn.stdpath("data")
                  .. "/codecompanion-history",
              title_generation_opts = {
                adapter = "copilot",
                model = "claude-haiku-5.5",
                refresh_every_n_prompts = 0,
                max_refreshes = 3,

                format_title = function(original_title)
                  return original_title
                end,
              },

              summary = {
                create_summary_keymap = "gcs",
                browse_summaries_keymap = "gbs",
                generation_opts = {
                  adapter = "copilot",
                  model = "claude-haiku-5.5",
                  context_size = 90000,
                  include_references = true,
                  include_tool_outputs = true,
                },
              },

              memory = {
                auto_create_memories_on_summary_generation = true,
                vectorcode_exe = "vectorcode",
                tool_opts = {
                  default_num = 10,
                },
                notify = true,
                index_on_startup = false,
              },
            },
          },
        },

        display = {
          action_palette = {
            provider = "telescope",

            opts = {
              title = " CodeCompanion actions ",
            },
          },

          chat = {
            intro_message = "󰚩 CodeCompanion ready. Press ? for help.",
            separator = "─",
            show_settings = false,
            show_token_count = false,
            show_reasoning = true,
            fold_context = true,

            window = {
              layout = "vertical",
              width = 0.42,
              border = "rounded",
              title = " 󰚩 CodeCompanion ",

              opts = {
                number = false,
                relativenumber = false,
                signcolumn = "no",
                foldcolumn = "0",
                cursorline = false,
                wrap = true,
                linebreak = true,
                breakindent = true,
                spell = false,
                list = false,
                colorcolumn = "",
              },
            },
          },
        },

        prompt_library = require("ai.codecompanion.prompts").load(),

        opts = {
          log_level = "INFO",
        },
      }
    end,

    config = function(_, opts)
      require("codecompanion").setup(opts)

      vim.api.nvim_create_autocmd("DirChanged", {
        group = vim.api.nvim_create_augroup("mm4cn.codecompanion.skills", { clear = true }),
        callback = refresh_skill_dirs,
      })

      local ok, progress = pcall(require, "fidget.progress")
      if not ok then
        return
      end

      local spinner = {
        handles = {},
        completed = "󰗡 Completed",
        error = " Error",
        cancelled = "󰜺 Cancelled",
      }

      local function format_adapter(adapter)
        if type(adapter) ~= "table" then
          return "CodeCompanion"
        end

        local parts = {
          adapter.formatted_name
          or adapter.name
          or "CodeCompanion",
        }

        local model = adapter.model

        if type(model) == "table" then
          model = model.name
        end

        if type(model) == "string" and model ~= "" then
          table.insert(parts, "(" .. model .. ")")
        end

        return table.concat(parts, " ")
      end

      local spinner_group = vim.api.nvim_create_augroup(
        "mm4cn.codecompanion.spinner",
        { clear = true }
      )

      vim.api.nvim_create_autocmd("User", {
        pattern = "CodeCompanionRequestStarted",
        group = spinner_group,

        callback = function(args)
          local data = args.data or {}

          if not data.id or not data.adapter then
            return
          end

          local old_handle = spinner.handles[data.id]
          if old_handle then
            old_handle:finish()
          end

          spinner.handles[data.id] = progress.handle.create({
            title = "",
            message = " Sending...",

            lsp_client = {
              name = format_adapter(data.adapter),
            },
          })
        end,
      })

      vim.api.nvim_create_autocmd("User", {
        pattern = "CodeCompanionRequestFinished",
        group = spinner_group,

        callback = function(args)
          local data = args.data or {}

          if not data.id then
            return
          end

          local handle = spinner.handles[data.id]
          spinner.handles[data.id] = nil

          if not handle then
            return
          end

          if data.status == "success" then
            handle.message = spinner.completed
          elseif data.status == "error" then
            handle.message = spinner.error
          else
            handle.message = spinner.cancelled
          end

          handle:finish()
        end,
      })
    end,
  },
}
