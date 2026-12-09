local Chat = require("codecompanion.interactions.chat")
local constants = require("codecompanion.config").constants
local profiles = require("ai.codecompanion.subagents.profiles")
local approvals = require(
  "codecompanion.interactions.chat.tools.approvals"
)

local M = {}

local function resolve_approval_mode(parent)
  local mode = approvals:get_mode(parent.bufnr)

  -- Preserve CodeCompanion's auto policy, including protected-tool prompts.
  -- Never inherit YOLO into a delegated chat; unknown modes fail closed.
  if mode == "auto" then
    return "auto"
  end

  return "ask"
end

local function resolve_auto_model(adapter)
  local model_schema = adapter.schema and adapter.schema.model
  if not model_schema then
    return nil
  end

  local choices = model_schema.choices
  if type(choices) == "function" then
    local ok, available = pcall(choices, adapter, { async = true })
    choices = ok and available or nil
  end

  if type(choices) == "table" then
    for key, choice in pairs(choices) do
      local id = type(key) == "string" and key or nil
      local label

      if type(choice) == "table" then
        id = id or choice.id or choice.modelId
        label = choice.formatted_name or choice.name
      elseif type(choice) == "string" then
        id = id or choice
        label = choice
      end

      if (type(id) == "string" and id:lower() == "auto")
        or (type(label) == "string" and label:lower() == "auto")
      then
        return id or "auto"
      end
    end
  end

  -- Copilot advertises Auto as a built-in model, even while its dynamic
  -- model list is still loading asynchronously.
  if adapter.name == "copilot" or model_schema.default == "auto" then
    return "auto"
  end
end

local function subagent_adapter(parent)
  local adapter = vim.deepcopy(parent.adapter)
  local model = resolve_auto_model(adapter)

  if model then
    return require("codecompanion.adapters").set_model({
      adapter = adapter,
      model = model,
    })
  end

  return adapter
end

local SYSTEM_PROMPT = [[
You are an independent software engineering subagent.

Execute only the delegated task.
Use only the capabilities assigned to your profile.
Do not perform unrelated changes or commands.
Do not delegate tasks to other agents.

Return concise findings, relevant file paths,
line numbers, uncertainties and recommendations.

Your response will be consumed by a parent agent.
]]

local function extract_result(chat)
  for i = #chat.messages, 1, -1 do
    local message = chat.messages[i]

    if message.role == constants.LLM_ROLE
        and type(message.content) == "string"
        and vim.trim(message.content) ~= ""
    then
      return message.content
    end
  end

  return nil
end

local function extract_history(chat)
  local history = {}

  for _, message in ipairs(chat.messages or {}) do
    local entry = {
      role = message.role,
      content = message.content,
    }

    if message.tools then
      entry.tool_calls = message.tools.calls
      entry.tool_call_id = message.tools.call_id
      entry.tool_name = message.tools.name
    end

    history[#history + 1] = entry
  end

  return history
end

function M.spawn(parent, task, opts, callback)
  local child
  local completed = false
  local approval_autocmd

  local function finish(status, data)
    if completed then
      return
    end

    completed = true

    vim.schedule(function()
      local history = child and extract_history(child) or {}

      if approval_autocmd then
        pcall(vim.api.nvim_del_autocmd, approval_autocmd)
        approval_autocmd = nil
      end

      if child then
        pcall(function()
          if child.current_request then
            child:stop()
          end
          if child.ui and child.ui:is_visible() then
            child.ui:hide()
          end
          child:close()
        end)
      end

      callback({
        task = task,
        status = status,
        data = data,
        history = history,
      })
    end)
  end

  local ok, err = pcall(function()
    local profile = assert(
      profiles[task.profile],
      "Unknown subagent profile"
    )

    child = Chat.new({
      adapter = subagent_adapter(parent),
      settings = vim.deepcopy(parent.settings),
      buffer_context = vim.deepcopy(parent.buffer_context),

      hidden = true,
      auto_submit = false,
      ignore_system_prompt = true,
      stop_context_insertion = true,
      approval_mode = resolve_approval_mode(parent),

      tools = "none",
      skills = "none",
      mcp_servers = "none",

      callbacks = {
        on_completed = {
          function(chat, event)
            if event.error or event.status == "error" then
              finish("error", event.error or "Request failed")
              return
            end

            local output = extract_result(chat)

            if output then
              finish("success", output)
            else
              finish("error", "Empty subagent response")
            end
          end,
        },

        on_cancelled = {
          function()
            finish("error", "Subagent cancelled")
          end,
        },
      },
    })

    assert(child, "Failed to create subagent chat")

    -- Tool approvals are rendered into the chat buffer. Hidden chats have no
    -- window, so expose the child chat as soon as its approval is requested.
    approval_autocmd = vim.api.nvim_create_autocmd("User", {
      pattern = "CodeCompanionToolApprovalRequested",
      callback = function(event)
        if event.data and event.data.bufnr == child.bufnr then
          local opened, open_err = pcall(function()
            -- Chat.open swaps out the current chat (usually the parent), so
            -- open this approval window directly and leave the parent visible.
            child.ui:open()
          end)
          if not opened then
            vim.notify(
              "Subagent approval is pending, but its chat could not be opened: " .. tostring(open_err),
              vim.log.levels.ERROR
            )
          end
        end
      end,
    })

    child:add_message({
      role = constants.SYSTEM_ROLE,
      content = SYSTEM_PROMPT .. "\n" .. profile.prompt,
    }, { visible = false })

    for _, tool in ipairs(profile.tools) do
      child.tool_registry:add(tool)
    end

    child:add_message({
      role = constants.USER_ROLE,
      content = task.task,
    }, { visible = false })

    child:submit({ auto_submit = true })
  end)

  if not ok then
    finish("error", tostring(err))
  end

  vim.defer_fn(function()
    finish("error", "Subagent timed out")
  end, opts.timeout or 180000)

  return {
    cancel = function()
      finish("error", "Subagent cancelled")
    end,
  }
end

return M
