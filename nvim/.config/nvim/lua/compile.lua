-- Compile the project (Maven/Gradle) and put compiler errors in the quickfix list
local M = {}

local running = false

local function build_cmd()
  local root = vim.fs.root(0, { "mvnw", "gradlew" })
    or vim.fs.root(0, { "pom.xml", "build.gradle.kts", "build.gradle" })
  if not root then return nil end

  local function has(f) return vim.uv.fs_stat(root .. "/" .. f) ~= nil end
  if has("pom.xml") then
    local mvn = has("mvnw") and "./mvnw" or "mvn"
    return { mvn, "-B", "-q", "test-compile" }, root
  end
  local gradle = has("gradlew") and "./gradlew" or "gradle"
  return { gradle, "testClasses", "--console=plain", "-q" }, root
end

-- Supported formats:
--   e: file:///path/File.kt:12:5 msg          (Kotlin 2.x, Gradle)
--   [ERROR] file:///path/File.kt:12:5 msg     (Kotlin 2.x, Maven)
--   e: /path/File.kt: (12, 5): msg            (Kotlin 1.x)
--   [ERROR] /path/File.java:[12,5] msg        (Java, Maven)
--   /path/File.java:12: error: msg            (Java, Gradle)
local function parse(line)
  local kind, rest = "E", nil
  rest = line:match("^%[ERROR%] (.*)") or line:match("^e: (.*)")
  if not rest then
    rest = line:match("^%[WARNING%] (.*)") or line:match("^w: (.*)")
    kind = "W"
  end
  rest = rest or line

  local file, lnum, col, text = rest:match("^file://(/[^:]+):(%d+):(%d+):? (.*)")
  if not file then file, lnum, col, text = rest:match("^(/[^:]+): %((%d+), (%d+)%):? (.*)") end
  if not file then file, lnum, col, text = rest:match("^(/[^:]+):%[(%d+),(%d+)%] (.*)") end
  if not file then
    local t
    file, lnum, t, text = rest:match("^(/[^:]+%.java):(%d+): (%a+): (.*)")
    if t then kind = t == "error" and "E" or "W" end
  end
  if not file then return nil end

  return {
    filename = vim.uri_decode(file),
    lnum = tonumber(lnum),
    col = tonumber(col) or 1,
    text = text,
    type = kind,
  }
end

function M.compile()
  if running then
    vim.notify("Kompilering kjører allerede", vim.log.levels.WARN)
    return
  end
  local cmd, root = build_cmd()
  if not cmd then
    vim.notify("Fant ingen pom.xml eller Gradle-bygg", vim.log.levels.ERROR)
    return
  end

  running = true
  local start = vim.uv.hrtime()
  vim.notify("Kompilerer: " .. table.concat(cmd, " "))

  vim.system(cmd, { cwd = root, text = true }, function(res)
    vim.schedule(function()
      running = false
      local secs = (vim.uv.hrtime() - start) / 1e9
      local errors, warnings, seen = {}, {}, {}

      local output = (res.stdout or "") .. "\n" .. (res.stderr or "")
      for line in output:gmatch("[^\r\n]+") do
        local item = parse(line)
        if item then
          local key = item.filename .. ":" .. item.lnum .. ":" .. item.col .. ":" .. item.text
          if not seen[key] then
            seen[key] = true
            table.insert(item.type == "E" and errors or warnings, item)
          end
        end
      end

      local items = vim.list_extend(errors, warnings)
      vim.fn.setqflist({}, " ", { title = "Compile", items = items })

      if #items > 0 then
        vim.notify(string.format("%d feil, %d advarsler (%.1fs)", #items - #warnings, #warnings, secs),
          #warnings == #items and vim.log.levels.WARN or vim.log.levels.ERROR)
        vim.cmd("copen")
      elseif res.code ~= 0 then
        vim.notify(string.format("Bygget feilet (%.1fs), men fant ingen kompileringsfeil:\n%s", secs,
          vim.trim(output):sub(-2000)), vim.log.levels.ERROR)
      else
        vim.notify(string.format("Kompilering OK (%.1fs)", secs))
      end
    end)
  end)
end

vim.api.nvim_create_user_command("Compile", M.compile, { desc = "Compile project, errors to quickfix" })

return M
