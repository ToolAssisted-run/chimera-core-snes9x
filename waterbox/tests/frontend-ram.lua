-- Frontend witness for the Snes9x package: run the core inside
-- Chimera for a fixed number of frames with nothing pressed, then dump the
-- whole WRAM domain. The driver compares that dump byte-for-byte against
-- the native reference (run-native --dump-domain).
--
-- Job description comes from the file named by the MINIHAWK_JOB env var:
--   frames=<how many frames to advance>
--   out=<path to write the RAM dump (binary)>
--   meta=<path to write result metadata (text)>
--   shot=<optional path to write a screenshot>

local DOMAIN = "WRAM"

local function writeAll(path, data)
	local f = assert(io.open(path, "wb"))
	f:write(data)
	f:close()
end

local meta = {}
local function finish(status, detail)
	local lines = {
		"status=" .. status,
		"detail=" .. (detail or ""),
		"frames=" .. (meta.frames or 0),
		"lag=" .. (meta.lag or 0),
		"ramsize=" .. (meta.ramsize or 0),
		"ramhash=" .. (meta.ramhash or ""),
	}
	if meta.metaPath then
		writeAll(meta.metaPath, table.concat(lines, "\n") .. "\n")
	end
	client.exit()
end

local function main()
	local jobPath = os.getenv("MINIHAWK_JOB")
	if jobPath == nil then
		error("MINIHAWK_JOB env var not set")
	end
	local job = {}
	for line in io.lines(jobPath) do
		local k, v = line:match("^([^=]+)=(.*)$")
		if k then job[k] = v end
	end
	meta.metaPath = job.meta

	if emu.getcorename() ~= "Snes9x" then
		finish("ERROR", "wrong core: " .. tostring(emu.getcorename()))
	end

	pcall(function() client.speedmode(6400) end)
	pcall(function() client.invisibleemulation(true) end)

	-- job "hold=" names buttons (comma separated) pressed on EVERY frame, so a
	-- settings leg can prove input flows (an idle machine cannot see its ports)
	local held = {}
	if job.hold ~= nil and job.hold ~= "" then
		for name in string.gmatch(job.hold, "[^,]+") do
			held[name] = true
		end
	end

	-- In Chimera's window the movie is what plays: a script's joypad.set reaches
	-- the core only while TAStudio is recording, so turn that on before holding.
	if next(held) ~= nil then
		pcall(function() tastudio.setrecording(true) end)
		if not tastudio.getrecording() then
			finish("ERROR", "TAStudio would not record, so the held buttons cannot reach the core")
		end
	end

	local frames = tonumber(job.frames) or 120
	for _ = 1, frames do
		if next(held) ~= nil then
			joypad.set(held)
		end
		emu.frameadvance()
	end

	meta.frames = emu.framecount()
	meta.lag = emu.lagcount()
	pcall(function()
		memory.usememorydomain(DOMAIN)
		meta.ramsize = memory.getcurrentmemorydomainsize()
		meta.ramhash = memory.hash_region(0, meta.ramsize, DOMAIN)
	end)

	if job.shot ~= nil and job.shot ~= "" then
		client.screenshot(job.shot)
	end

	local ram = memory.read_bytes_as_array(0, meta.ramsize, DOMAIN)
	local chunks = {}
	for i = 1, #ram do
		chunks[i] = string.char(ram[i])
	end
	writeAll(job.out, table.concat(chunks))

	finish("OK", "")
end

local ok, err = xpcall(main, debug.traceback)
if not ok then
	finish("ERROR", (tostring(err):gsub("%s+", " ")))
end
