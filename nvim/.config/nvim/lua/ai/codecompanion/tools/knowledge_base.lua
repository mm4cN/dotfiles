local helpers = require("codecompanion.interactions.chat.tools.builtin.helpers")

local fmt = string.format

local INDEX_NAME = "INDEX.md"
local VALID_STATUS = {
  mixed = true,
  observed = true,
  provisional = true,
  verified = true,
}

local function result(status, data)
  return { status = status, data = data }
end

local function get_root(self)
  local opts = self.tool and self.tool.opts or {}
  return vim.fs.normalize(vim.fn.expand(opts.root or "~/.ai-knowledge"))
end

local function read_text(path)
  if vim.fn.filereadable(path) ~= 1 then
    return nil, fmt("File does not exist: %s", path)
  end

  local ok, lines = pcall(vim.fn.readfile, path)
  if not ok then
    return nil, lines
  end

  return table.concat(lines, "\n")
end

local function write_atomic(path, content)
  local parent = vim.fs.dirname(path)
  if vim.fn.mkdir(parent, "p") == 0 and vim.fn.isdirectory(parent) ~= 1 then
    return false, fmt("Could not create directory: %s", parent)
  end

  local temporary_path = fmt("%s.tmp.%d", path, vim.fn.getpid())
  local normalized_content = content:gsub("\n$", "")
  local lines = normalized_content == "" and {} or vim.split(normalized_content, "\n", { plain = true })
  local write_ok, write_error = pcall(vim.fn.writefile, lines, temporary_path)

  if not write_ok then
    return false, write_error
  end

  if vim.fn.rename(temporary_path, path) ~= 0 then
    vim.fn.delete(temporary_path)
    return false, fmt("Could not replace file: %s", path)
  end

  return true
end

local function decode_metadata(content)
  local lines = vim.split(content, "\n", { plain = true })
  if lines[1] ~= "---" then
    return nil, "Missing metadata frontmatter"
  end

  local metadata = {}
  local closing_line

  for line_number = 2, #lines do
    local line = lines[line_number]
    if line == "---" then
      closing_line = line_number
      break
    end

    local key, encoded_value = line:match("^([%w_]+):%s*(.+)$")
    if not key then
      return nil, fmt("Invalid metadata at line %d", line_number)
    end

    local ok, value = pcall(vim.json.decode, encoded_value)
    if not ok then
      return nil, fmt("Invalid metadata value for %s", key)
    end
    metadata[key] = value
  end

  if not closing_line then
    return nil, "Unclosed metadata frontmatter"
  end

  return metadata
end

local function encode_metadata(metadata)
  local keys = {
    "id",
    "title",
    "scope",
    "project",
    "domain",
    "status",
    "language",
    "tags",
    "contains",
    "sources",
    "created",
    "updated",
  }
  local lines = { "---" }

  for _, key in ipairs(keys) do
    if metadata[key] ~= nil then
      table.insert(lines, fmt("%s: %s", key, vim.json.encode(metadata[key])))
    end
  end

  table.insert(lines, "---")
  return table.concat(lines, "\n")
end

local function normalize_component(value, field)
  if type(value) ~= "string" or vim.trim(value) == "" then
    return nil, fmt("%s must be a non-empty string", field)
  end

  local component = vim.trim(value):lower():gsub("[^a-z0-9._-]+", "-")
  component = component:gsub("^-+", ""):gsub("-+$", "")
  if component == "" or component == "." or component == ".." then
    return nil, fmt("%s cannot be converted to a safe path component", field)
  end

  return component
end

local function normalize_project(value)
  if type(value) ~= "string" or vim.trim(value) == "" then
    return nil, "project is required for project-scoped knowledge"
  end

  local project = vim.trim(value)
  project = project:gsub("^git@([^:]+):", "%1/")
  project = project:gsub("^https?://", "")
  project = project:gsub("^ssh://git@", "")
  project = project:gsub("%.git$", "")
  project = project:gsub("^/+", ""):gsub("/+$", "")

  local components = {}
  for component in project:gmatch("[^/]+") do
    local normalized, normalize_error = normalize_component(component, "project")
    if not normalized then
      return nil, normalize_error
    end
    table.insert(components, normalized)
  end

  if #components < 2 then
    return nil, "project must identify a remote repository or a local project namespace"
  end

  return table.concat(components, "/")
end

local function normalize_string_list(value, field, required)
  if value == nil and not required then
    return {}
  end
  if type(value) ~= "table" or (required and #value == 0) then
    return nil, fmt("%s must be %slist of strings", field, required and "a non-empty " or "a ")
  end

  local normalized = {}
  for _, item in ipairs(value) do
    if type(item) ~= "string" or vim.trim(item) == "" then
      return nil, fmt("%s must contain only non-empty strings", field)
    end
    table.insert(normalized, vim.trim(item))
  end

  return normalized
end

local function safe_relative_path(root, relative_path)
  local is_absolute = type(relative_path) == "string"
    and (vim.startswith(relative_path, "/") or relative_path:match("^%a:[/\\]"))
  if type(relative_path) ~= "string" or relative_path == "" or is_absolute then
    return nil, "path must be relative to the knowledge base"
  end

  for component in relative_path:gmatch("[^/]+") do
    if component == ".." then
      return nil, "path cannot contain parent directory traversal"
    end
  end

  local full_path = vim.fs.normalize(vim.fs.joinpath(root, relative_path))
  if full_path ~= root and not vim.startswith(full_path, root .. "/") then
    return nil, "path resolves outside the knowledge base"
  end

  return full_path
end

local function build_entry(args)
  if args.scope ~= "general" and args.scope ~= "project" then
    return nil, "scope must be general or project"
  end
  if type(args.title) ~= "string" or vim.trim(args.title) == "" then
    return nil, "title must be a non-empty string"
  end
  if not VALID_STATUS[args.status] then
    return nil, "status must be verified, observed, provisional, or mixed"
  end
  if type(args.body) ~= "string" or vim.trim(args.body) == "" then
    return nil, "body must be non-empty Markdown"
  end

  local domain, domain_error = normalize_component(args.domain, "domain")
  if not domain then
    return nil, domain_error
  end
  local slug, slug_error = normalize_component(args.slug, "slug")
  if not slug then
    return nil, slug_error
  end
  local tags, tags_error = normalize_string_list(args.tags, "tags", false)
  if not tags then
    return nil, tags_error
  end
  local contains, contains_error = normalize_string_list(args.contains, "contains", true)
  if not contains then
    return nil, contains_error
  end
  local sources, sources_error = normalize_string_list(args.sources, "sources", false)
  if not sources then
    return nil, sources_error
  end

  local path_parts = { args.scope == "general" and "general" or "projects" }
  local project
  if args.scope == "project" then
    local project_error
    project, project_error = normalize_project(args.project)
    if not project then
      return nil, project_error
    end
    vim.list_extend(path_parts, vim.split(project, "/", { plain = true }))
  end
  table.insert(path_parts, domain)
  table.insert(path_parts, slug .. ".md")

  local relative_path = table.concat(path_parts, "/")
  return {
    metadata = {
      id = relative_path:sub(1, -4),
      title = vim.trim(args.title),
      scope = args.scope,
      project = project,
      domain = domain,
      status = args.status,
      language = "en",
      tags = tags,
      contains = contains,
      sources = sources,
    },
    body = vim.trim(args.body),
    relative_path = relative_path,
  }
end

local function collect_entries(root)
  if vim.fn.isdirectory(root) ~= 1 then
    return {}
  end

  local entries = {}
  for relative_path, entry_type in vim.fs.dir(root, { depth = 20 }) do
    if entry_type == "file" and relative_path:sub(-3) == ".md" and relative_path ~= INDEX_NAME then
      local content, read_error = read_text(vim.fs.joinpath(root, relative_path))
      if not content then
        return nil, read_error
      end
      local metadata, metadata_error = decode_metadata(content)
      if not metadata then
        return nil, fmt("Cannot index %s: %s", relative_path, metadata_error)
      end
      table.insert(entries, { metadata = metadata, relative_path = relative_path })
    end
  end

  table.sort(entries, function(left, right)
    local left_key = table.concat({
      left.metadata.scope or "",
      left.metadata.project or "",
      left.metadata.domain or "",
      left.metadata.title or "",
    }, "\0")
    local right_key = table.concat({
      right.metadata.scope or "",
      right.metadata.project or "",
      right.metadata.domain or "",
      right.metadata.title or "",
    }, "\0")
    return left_key < right_key
  end)

  return entries
end

local function append_entry(lines, entry)
  local metadata = entry.metadata
  table.insert(lines, fmt("- [%s](%s)", metadata.title, entry.relative_path))
  table.insert(lines, fmt("  - Contains: %s", table.concat(metadata.contains or {}, "; ")))
  table.insert(lines, fmt("  - Status: %s", metadata.status or "unknown"))
  if metadata.tags and #metadata.tags > 0 then
    table.insert(lines, fmt("  - Tags: %s", table.concat(metadata.tags, ", ")))
  end
end

local function render_index(entries)
  local lines = {
    "# AI Knowledge Index",
    "",
    "This file is generated from entry metadata. Do not edit it by hand.",
    "Knowledge is loaded only when explicitly requested.",
    "",
    "## General knowledge",
    "",
  }

  local general_count = 0
  local current_domain
  for _, entry in ipairs(entries) do
    if entry.metadata.scope == "general" then
      general_count = general_count + 1
      if entry.metadata.domain ~= current_domain then
        current_domain = entry.metadata.domain
        table.insert(lines, "### " .. current_domain)
        table.insert(lines, "")
      end
      append_entry(lines, entry)
      table.insert(lines, "")
    end
  end
  if general_count == 0 then
    table.insert(lines, "No general knowledge has been saved.")
    table.insert(lines, "")
  end

  table.insert(lines, "## Project knowledge")
  table.insert(lines, "")
  local project_count = 0
  local current_project
  current_domain = nil
  for _, entry in ipairs(entries) do
    if entry.metadata.scope == "project" then
      project_count = project_count + 1
      if entry.metadata.project ~= current_project then
        current_project = entry.metadata.project
        current_domain = nil
        table.insert(lines, "### " .. current_project)
        table.insert(lines, "")
      end
      if entry.metadata.domain ~= current_domain then
        current_domain = entry.metadata.domain
        table.insert(lines, "#### " .. current_domain)
        table.insert(lines, "")
      end
      append_entry(lines, entry)
      table.insert(lines, "")
    end
  end
  if project_count == 0 then
    table.insert(lines, "No project knowledge has been saved.")
    table.insert(lines, "")
  end

  return table.concat(lines, "\n")
end

local function inspect(root)
  local index_path = vim.fs.joinpath(root, INDEX_NAME)
  if vim.fn.filereadable(index_path) ~= 1 then
    return result("success", "The knowledge base is empty. It will be created after the first approved save.")
  end

  local content, read_error = read_text(index_path)
  if not content then
    return result("error", read_error)
  end
  return result("success", content)
end

local function read_entry(root, relative_path)
  local path, path_error = safe_relative_path(root, relative_path)
  if not path then
    return result("error", path_error)
  end
  if path:sub(-3) ~= ".md" then
    return result("error", "Only Markdown files can be read from the knowledge base")
  end

  local content, read_error = read_text(path)
  if not content then
    return result("error", read_error)
  end
  return result("success", content)
end

local function save_entry(self, args)
  local entry, entry_error = build_entry(args)
  if not entry then
    return result("error", entry_error)
  end

  local root = get_root(self)
  local entry_path = vim.fs.joinpath(root, entry.relative_path)
  local previous_content = read_text(entry_path)
  if previous_content then
    local previous_metadata = decode_metadata(previous_content)
    entry.metadata.created = previous_metadata and previous_metadata.created or os.date("%Y-%m-%d")
  else
    entry.metadata.created = os.date("%Y-%m-%d")
  end
  entry.metadata.updated = os.date("%Y-%m-%d")

  local entry_content = encode_metadata(entry.metadata) .. "\n\n" .. entry.body .. "\n"
  local write_ok, write_error = write_atomic(entry_path, entry_content)
  if not write_ok then
    return result("error", write_error)
  end

  local entries, collect_error = collect_entries(root)
  local index_ok, index_error
  if entries then
    local render_ok, index_content = pcall(render_index, entries)
    if render_ok then
      index_ok, index_error = write_atomic(vim.fs.joinpath(root, INDEX_NAME), index_content)
    else
      index_error = index_content
    end
  end

  if not entries or not index_ok then
    if previous_content then
      write_atomic(entry_path, previous_content)
    else
      vim.fn.delete(entry_path)
    end
    return result("error", collect_error or index_error or "Could not rebuild the knowledge index")
  end

  return result("success", fmt("Saved %s and regenerated %s", entry.relative_path, INDEX_NAME))
end

---@class CodeCompanion.Tool.KnowledgeBase: CodeCompanion.Tools.Tool
return {
  name = "knowledge_base",
  cmds = {
    function(self, args)
      local root = get_root(self)
      if args.operation == "inspect" then
        return inspect(root)
      elseif args.operation == "read" then
        return read_entry(root, args.path)
      elseif args.operation == "save" then
        return save_entry(self, args)
      end
      return result("error", "operation must be inspect, read, or save")
    end,
  },
  schema = {
    type = "function",
    ["function"] = {
      name = "knowledge_base",
      description = "Inspect, read, or save curated Markdown knowledge in ~/.ai-knowledge. The tool never loads knowledge automatically. Save creates or updates one entry and regenerates INDEX.md from entry metadata. It cannot delete entries.",
      parameters = {
        type = "object",
        properties = {
          operation = {
            type = "string",
            enum = { "inspect", "read", "save" },
            description = "inspect returns INDEX.md, read returns one relative Markdown path, and save creates or updates one curated entry.",
          },
          path = {
            type = "string",
            description = "Relative Markdown path required by read, such as general/build/conan.md.",
          },
          scope = {
            type = "string",
            enum = { "general", "project" },
            description = "Knowledge scope required by save.",
          },
          project = {
            type = "string",
            description = "Canonical host/owner/repository or local project namespace. Required for project scope.",
          },
          domain = {
            type = "string",
            description = "Short domain used as a directory, such as build-systems or audio.",
          },
          slug = {
            type = "string",
            description = "Short descriptive filename without the .md extension.",
          },
          title = {
            type = "string",
            description = "Human-readable English title.",
          },
          status = {
            type = "string",
            enum = { "verified", "observed", "provisional", "mixed" },
            description = "Evidence status for the entry.",
          },
          tags = {
            type = "array",
            items = { type = "string" },
            description = "Optional concise search terms.",
          },
          contains = {
            type = "array",
            items = { type = "string" },
            description = "Required short English descriptions of the information contained in the entry.",
          },
          sources = {
            type = "array",
            items = { type = "string" },
            description = "Optional source paths, revisions, specification sections, commands, or tests.",
          },
          body = {
            type = "string",
            description = "Required Markdown body written in plain technical English.",
          },
        },
        required = { "operation" },
      },
    },
  },
  system_prompt = [[
The knowledge_base tool accesses the user's curated knowledge archive only when explicitly invoked.
Call inspect before a save, then read only entries that may overlap with the new knowledge.
Use save only for durable, curated knowledge written in plain technical English.
Do not treat the archive as automatic memory and do not load unrelated entries.
]],
  output = {
    cmd_string = function(self)
      return table.concat({
        self.args.operation or "unknown",
        self.args.scope or "",
        self.args.project or "",
        self.args.domain or "",
        self.args.slug or self.args.path or "",
      }, ":")
    end,
    prompt = function(self)
      local args = self.args
      if args.operation ~= "save" then
        return nil
      end

      local path
      local entry = build_entry(args)
      if entry then
        path = entry.relative_path
      else
        path = "an invalid path"
      end
      return table.concat({
        "Save this knowledge entry and regenerate INDEX.md?",
        fmt("Path: ~/.ai-knowledge/%s", path),
        fmt("Title: %s", args.title or ""),
        fmt("Scope: %s", args.scope or ""),
        fmt("Contains: %s", table.concat(args.contains or {}, "; ")),
      }, "\n")
    end,
    success = function(self, stdout, meta)
      local output = vim.iter(stdout):flatten():join("\n")
      meta.tools.chat:add_tool_output(self, { content = output })
    end,
    error = function(self, stderr, meta)
      local output = vim.iter(stderr):flatten():join("\n")
      meta.tools.chat:add_tool_output(self, { content = output })
    end,
    rejected = function(self, meta)
      helpers.rejected(
        self,
        vim.tbl_extend("force", { message = "The user rejected the knowledge update" }, meta or {})
      )
    end,
  },
}
