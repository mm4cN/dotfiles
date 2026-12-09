local runner = require("ai.codecompanion.subagents.runner")
local profiles = require("ai.codecompanion.subagents.profiles")

local M = {}

function M.dispatch(parent, tasks, opts, callback)
  local results = {}
  local handles = {}

  local next_index = 1
  local running = 0
  local completed = 0
  local cancelled = false
  local exclusive_running = false

  local limit = math.max(1, opts.max_concurrent or 3)

  local pump

  pump = function()
    if cancelled then
      return
    end

    if completed == #tasks then
      callback(results)
      return
    end

    while running < limit and next_index <= #tasks do
      if exclusive_running then
        break
      end

      local index = next_index
      local profile = assert(
        profiles[tasks[index].profile],
        "Unknown subagent profile"
      )
      local exclusive = profile.exclusive == true

      if exclusive and running > 0 then
        break
      end

      if exclusive then
        exclusive_running = true
      end

      next_index = next_index + 1
      running = running + 1

      handles[index] = runner.spawn(
        parent,
        tasks[index],
        opts,
        function(result)
          handles[index] = nil

          if cancelled then
            return
          end

          results[index] = result

          running = running - 1
          completed = completed + 1

          if exclusive then
            exclusive_running = false
          end

          pump()
        end
      )
    end
  end

  pump()

  return {
    cancel = function()
      cancelled = true

      for _, handle in pairs(handles) do
        handle.cancel()
      end
    end,
  }
end

return M
