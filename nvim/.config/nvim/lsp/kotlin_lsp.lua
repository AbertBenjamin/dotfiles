local mason_bin = vim.fn.stdpath("data") .. "/mason/bin/intellij-server"

-- One server per project, shared by every nvim through a unix socket: the
-- server refuses to start a second time on the same --system-path. The first
-- nvim starts it in the background, and it stops 10 minutes after the last
-- nvim disconnects. The project is the client's root_dir, not nvim's cwd.
local sock_dir = vim.fs.joinpath(vim.env.TMPDIR or "/tmp", "kotlin-lsp")

local function server_alive(sock)
  if not vim.uv.fs_stat(sock) then return false end
  local pipe = assert(vim.uv.new_pipe(false))
  local done, ok = false, false
  pipe:connect(sock, function(err)
    ok, done = not err, true
  end)
  vim.wait(1000, function() return done end, 10)
  pipe:close()
  return ok
end

local function connect(dispatchers, config)
  local root = config.root_dir or vim.fn.getcwd()
  local cache_dir = vim.fn.expand("~/.cache/kotlin-lsp-workspaces/" .. vim.fs.basename(root))
  local sock = vim.fs.joinpath(sock_dir, vim.fn.sha256(cache_dir):sub(1, 16) .. ".sock")
  if not server_alive(sock) then
    vim.fn.mkdir(sock_dir, "p", tonumber("700", 8))
    vim.uv.fs_unlink(sock)
    local log = sock:gsub("%.sock$", ".log")
    local exited = false
    vim.system({
      "sh", "-c", 'exec "$@" >"$0" 2>&1', log,
      mason_bin, "--unix-socket=" .. sock, "--multi-client", "--idle-timeout=10m",
      "--system-path=" .. cache_dir,
    }, { detach = true, stdout = false, stderr = false }, function() exited = true end)
    -- The socket file appears before the server accepts connections
    local deadline = vim.uv.hrtime() + 30e9
    while not exited and not server_alive(sock) and vim.uv.hrtime() < deadline do
      vim.wait(200)
    end
    if not server_alive(sock) then
      local output = table.concat(vim.fn.readfile(log, "", -5), "\n")
      vim.notify("kotlin_lsp did not start (" .. log .. "):\n" .. output, vim.log.levels.ERROR)
    end
  end
  return vim.lsp.rpc.connect(sock)(dispatchers)
end

-- Decompiler for jar:// and jrt:// URIs (go-to-definition into compiled classes)
local function decompile(uri)
  local clients = vim.lsp.get_clients({ name = "kotlin_lsp" })
  if #clients == 0 then return end

  local buf = vim.api.nvim_get_current_buf()
  vim.bo[buf].modifiable = true
  vim.bo[buf].swapfile = false
  vim.bo[buf].buftype = "nofile"

  local done = false
  clients[1]:request("workspace/executeCommand", {
    command = "decompile",
    arguments = { uri },
  }, function(err, result)
    if err or not result then return end
    local normalized = string.gsub(result.code, "\r\n", "\n")
    local lines = vim.split(normalized, "\n", { plain = true })
    vim.schedule(function()
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
      if result.language then
        vim.bo[buf].filetype = result.language:lower()
      end
      vim.bo[buf].modifiable = false
      done = true
    end)
  end, buf)

  vim.wait(5000, function() return done end)
end

local augroup = vim.api.nvim_create_augroup("KotlinDecompile", { clear = true })
for _, protocol in ipairs({ "jar", "jrt" }) do
  vim.api.nvim_create_autocmd("BufReadCmd", {
    pattern = protocol .. "://*",
    group = augroup,
    callback = function()
      decompile(vim.fn.expand("<amatch>"))
    end,
  })
end

return {
  cmd = connect,
  filetypes = { "kotlin" },
  root_markers = { "settings.gradle", "settings.gradle.kts", "build.gradle", "build.gradle.kts", "pom.xml", "mvnw", "gradlew" },
  settings = {
    ["jetbrains.kotlin.hints.parameters"] = true,
    ["jetbrains.kotlin.hints.parameters.compiled"] = true,
    ["jetbrains.kotlin.hints.parameters.excluded"] = false,
    ["jetbrains.kotlin.hints.settings.types.property"] = true,
    ["jetbrains.kotlin.hints.settings.types.variable"] = true,
    ["jetbrains.kotlin.hints.type.function.return"] = true,
    ["jetbrains.kotlin.hints.type.function.parameter"] = true,
    ["jetbrains.kotlin.hints.settings.lambda.return"] = true,
    ["jetbrains.kotlin.hints.lambda.receivers.parameters"] = true,
    ["jetbrains.kotlin.hints.settings.value.ranges"] = true,
    ["jetbrains.kotlin.hints.value.kotlin.time"] = true,
  },
  init_options = {
    defaultJdk = os.getenv("HOME") .. "/.sdkman/candidates/java/current",
  },
  capabilities = {
    textDocument = {
      inlayHint = {
        dynamicRegistration = true,
      },
    },
  },
  handlers = {
    ["workspace/configuration"] = function(_, params, ctx)
      local result = {}
      local settings = {
        ["jetbrains.kotlin"] = {
          hints = {
            parameters = true,
            ["parameters.compiled"] = true,
            ["parameters.excluded"] = false,
            settings = {
              types = { property = true, variable = true },
              lambda = { ["return"] = true },
              value = { ranges = true },
            },
            type = {
              ["function"] = { ["return"] = true, parameter = true },
            },
            lambda = {
              receivers = { parameters = true },
            },
            value = {
              kotlin = { time = true },
            },
          },
        },
      }
      for _, item in ipairs(params.items or {}) do
        if item.section and settings[item.section] then
          table.insert(result, settings[item.section])
        else
          table.insert(result, vim.NIL)
        end
      end
      return result
    end,
  },
}
