-- tht.lua: phan mod chay trong Lua cua game. Nap boi doan va o init_xlua (build.py), ngay truoc khi HLuaSystem chay.
-- Noi voi menu Java qua file trong persistentDataPath: tht_cmd.txt (menu -> Lua), tht_state.txt (Lua -> menu).
-- Khong tu hoi server deu dan: chi gui lenh khi nguoi dung bam nut.
local DIR, ENV, META = ...
local M = { msg = '' }
rawset(ENV, 'THT', M)
M.VER = '0.5.2'
M.dev = io.open(DIR .. 'tht_dev', 'r') ~= nil     -- chi may thu moi co file nay

function M.log(s)
	if not M.dev then return end
	local f = io.open(DIR .. 'tht_log.txt', 'a')
	if f then f:write(os.date('%H:%M:%S '), tostring(s), '\n') f:close() end
end

local function safe(name, fn, ...)
	local r = table.pack(pcall(fn, ...))
	if not r[1] then M.log('LOI ' .. name .. ': ' .. tostring(r[2])) return nil end
	return table.unpack(r, 2, r.n)
end

local function ctx() return CS.GameContext.GetIntance() end
local function canh() return CS.UnityEngine.SceneManagement.SceneManager.GetActiveScene().name end

local function pb(kind, data)
	return CS.PbMethodSerializer():Deserialize(CS.System.IO.MemoryStream(data), nil, CS.System.Type.GetType('pbdson.' .. kind .. ',PbMethodLib'))
end
local function vec(cv)      -- CommonVector -> { L = so, S = chu }
	local L, S = {}, {}
	if cv.aLong ~= nil then for i = 0, cv.aLong.Count - 1 do L[#L + 1] = cv.aLong[i] end end
	if cv.aString ~= nil then for i = 0, cv.aString.Count - 1 do S[#S + 1] = cv.aString[i] end end
	return { L = L, S = S }
end
local function list(o, f) local t = {} if o ~= nil then for i = 0, o.Count - 1 do t[#t + 1] = f(o[i]) end end return t end
local ONE = function(d) return vec(pb('CommonVector', d)) end
local MANY = function(d) return list(pb('ListCommonVector', d).aVector, vec) end
local MAIL = function(d) return list(pb('PbListMail', d).aMail, function(m)
	return { id = m.id, title = m.title, receive = m.receive == true or (tonumber(m.receive) or 0) ~= 0, bonus = m.bonus ~= nil and (m.bonus.Count or 1) or 0 } end) end
-- kieu goi tra loi cua tung lenh (khong co trong bang = CommonVector)
local KIND = { [307] = MANY, [117] = MANY, [118] = MANY, [219] = MAIL }

function M.show(v)
	if type(v) ~= 'table' then return tostring(v) end
	local t = {}
	for k, x in pairs(v) do t[#t + 1] = (type(k) == 'number' and '' or k .. '=') .. M.show(x) end
	return '{' .. table.concat(t, ',') .. '}'
end

-- ==== chay viec lan luot ====
local job, waitT, waitId, reply = nil, 0, nil, nil
local function sleep(t) waitT = t coroutine.yield() end
local function nghi() sleep(1.0 + math.random() * 0.9) end
-- gui 1 lenh roi doi tra loi cung ma (toi da 8 giay). Tra ve du lieu da giai, hoac nil.
local function ask(id, name, ...)
	reply, waitId = nil, id
	local d = ctx().dataSender
	d[name](d, ...)
	for _ = 1, 80 do sleep(0.1) if reply ~= nil then break end end
	waitId = nil
	if reply == nil then M.log(name .. ': khong tra loi') return nil end
	local ok, v = pcall(KIND[id] or ONE, reply)
	M.log(name .. ' -> ' .. (ok and M.show(v):sub(1, 700) or ('LOI ' .. tostring(v):sub(1, 200))))
	if ok then return v end
end

function M.run(name, fn)
	if job then M.msg = 'Đang làm việc khác, chờ chút.' return end
	job = coroutine.create(function()
		local ok, e = pcall(fn)
		if not ok then M.log('LOI ' .. name .. ': ' .. tostring(e)) M.msg = 'Lỗi khi ' .. name end
		if M.giam then
			M.giam = nil
			if M.auto then M.CMD.auto() end
			M.msg = 'Kim cương bị giảm giữa chừng nên đã dừng và tắt tự nhận quà.'
		end
	end)
	waitT = 0
end

-- ==== nhan qua mien phi. KHONG goi lenh nao ton kim cuong ====
-- quà online: 117 tra { {giay con cho, so mon da nhan}, mon1, mon2... }; 118 tra { {giay cho mon ke, so mon da nhan}, mon vua nhan }
function M.quaOnline()
	local o = ask(117, 'StatusBonusOnline')
	local h = o and o[1] and o[1].L
	if not h or #h < 2 then M.onlineAt = nil return false end
	local tong, nhan = #o - 1, false
	if h[2] < tong and h[1] <= 0 then
		nghi()
		local v = ask(118, 'ReceiveBonusOnline')
		if v and v[1] and #v[1].L >= 2 then h, nhan = v[1].L, true end
	end
	M.onlineAt = h[2] < tong and os.time() + math.max(h[1], 60) + math.random(3, 15) or nil
	return nhan
end

function M.nhan()
	local c = ctx()
	local gem, got = c.m_Gem, {}
	local function them(s) got[#got + 1] = s M.msg = 'Đang nhận: ' .. table.concat(got, ', ') end
	local function hut() if c.m_Gem < gem then M.giam = true error('kim cuong giam, dung lai') end gem = c.m_Gem end

	M.msg = 'Đang xem quà online...'
	if M.quaOnline() then them('quà online') end hut()

	nghi() M.msg = 'Đang xem thư...'
	local n = 0
	for _, m in ipairs(ask(219, 'MailRequestList') or {}) do
		if not m.receive and m.bonus > 0 then nghi() if ask(220, 'MailCollectBonus', m.id) then n = n + 1 end hut() end
	end
	if n > 0 then them(n .. ' thư') end

	nghi() M.msg = 'Đang xem nhiệm vụ ngày...'
	n = 0
	for _, q in ipairs(M.quest() or {}) do
		if q.xong then nghi() if ask(308, 'DailyQuestCollectReward', q.id) then n = n + 1 end hut() end
	end
	if n > 0 then them(n .. ' nhiệm vụ') end
	M.msg = #got > 0 and ('Đã nhận: ' .. table.concat(got, ', ')) or 'Chưa có quà nào nhận được lúc này.'
	M.msg = M.msg .. ' (' .. os.date('%H:%M') .. ')'
end

function M.quest()
	local v = ask(307, 'DailyQuestStatus')
	if not v then return nil end
	local t = {}
	for i = 2, #v do
		local L = v[i].L
		-- L = ma, trang thai (0 chua xong, 1 nhan duoc, 2 da nhan), tien do, dich, qua... (da doi chieu voi bang cua game 29/12/2026)
		t[#t + 1] = { id = L[1], co = L[3] or 0, goal = L[4] or 0, ten = v[i].S[1] or '', xong = L[2] == 1, roi = L[2] == 2 }
	end
	M.quests = t
	return t
end

M.CMD = {
	quest = function() M.run('xem nhiệm vụ', function()
		local q = M.quest()
		if not q then M.msg = 'Máy chủ không trả lời.' return end
		local s = { 'Nhiệm vụ ngày:' }
		for _, x in ipairs(q) do s[#s + 1] = '- ' .. x.ten .. ': ' .. x.co .. '/' .. x.goal .. (x.roi and ' (đã nhận)' or x.xong and ' (chờ nhận)' or '') end
		M.msg = table.concat(s, '\n')
	end) end,
	nhan = function() M.run('nhận quà', M.nhan) end,
	auto = function()
		M.auto = not M.auto
		if M.auto then local f = io.open(DIR .. 'tht_auto', 'w') if f then f:close() end M.nextAt = 0
		else os.remove(DIR .. 'tht_auto') M.msg = 'Đã tắt tự nhận quà.' end
	end,
}
if M.dev then
	M.CMD.lua = function(code) local f, e = load(code, 'dev', 't', ENV) M.log('=> ' .. tostring(e or select(2, pcall(f)))) end
end
M.ask, M.sleep, M.nghi = ask, sleep, nghi

function M.event(id, data)
	if id == waitId then reply = data end
	if M.dev then M.log('KEV ' .. tostring(id)) end
end

-- ==== tu nhan: 1 lan khi vao game, sau do moi gio 1 lan; quà online thi dung luc het gio cho ====
do local f = io.open(DIR .. 'tht_auto', 'r') M.auto = f ~= nil if f then f:close() end end
M.nextAt = 0
function M.sanSang()
	local c, sc = ctx(), CS.UnityEngine.SceneManagement.SceneManager.GetActiveScene().name
	return not sc:find('Login') and not sc:find('Battle') and (c.m_PlayerLevel or 0) > 0
end
local choVao = 0
function M.denHan()        -- viec nhan qua da toi gio (nil = chua)
	local now = os.time()
	if now >= M.nextAt then
		M.nextAt = now + 3600 + math.random(0, 300)
		return 'nhận quà', M.nhan
	elseif M.onlineAt and now >= M.onlineAt then
		M.onlineAt = nil
		return 'nhận quà online', function() if M.quaOnline() then M.msg = 'Đã nhận quà online (' .. os.date('%H:%M') .. ')' end end
	end
end
function M.autoTick()      -- moi giay 1 lan. Dang auto ai thi vong auto ai tu goi denHan giua 2 tran
	if not M.auto or job or M.ai then return end
	if not M.sanSang() then choVao = 0 return end
	choVao = choVao + 1
	if choVao < 8 then return end
	local ten, fn = M.denHan()
	if fn then M.run(ten, fn) end
end

-- ==== auto vuot ai: bam ho dung cac nut cua game, khong tu gui lenh danh. Tran do may chu tinh. ====
-- CampaignScene.ButtonBattleClick -> PopupFormation.ButtonActionClick -> BattleScene -> PopupBattleEnd.ButtonCloseClick -> CampaignScene
local ai, aiWait = nil, 0
local function doi(t) aiWait = t coroutine.yield() end
local function doiNguoi() doi(0.8 + math.random() * 0.9) end
local function tim(lop)
	local o = CS.UnityEngine.Object.FindObjectOfType(typeof(lop))
	if o ~= nil and not HCoreUtils.IsNull(o) then return o end
end
local function choDen(giay, f)      -- doi toi khi f() co gia tri, toi da `giay`
	local het = os.time() + giay
	repeat local v = f() if v then return v end doi(0.5) until os.time() > het
end
local function tenAi(id) return string.format('%d-%d', (id - 1) // 10 + 1, (id - 1) % 10 + 1) end
local function capAi() return CS.StaticData.m_LastCampaignLevelId end      -- ma ai dang can danh
local function dung(s) error({ dung = s }) end
local TEN = { ai = 'Auto ải: ', dau = 'Auto Đậu Thần: ' }        -- M.ai = viec dang chay ('ai' / 'dau') hoac false
local function bao(s) M.aiMsg = TEN[M.ai] .. s end
-- bang chen ngang khong ton gi, dong duoc: len cap, qua vua nhan, loi thoai dau dao
local function dongBang()
	for _, n in ipairs { 'PopupLevelUp', 'PopupShowBonusEffect', 'PopupCampaignFirst' } do
		local p = tim(CS[n])
		if p then
			doiNguoi()
			if n == 'PopupCampaignFirst' then CS.UnityEngine.Object.Destroy(p.gameObject) else p:ButtonCloseClick() end
			doi(0.8)
		end
	end
end

-- tu bang doi hinh p: vao tran, doi het tran, dong bang ket qua. true = thang. con() = bao dung khi nguoi choi da roi man
local function danhTran(p, ten, con)
	doiNguoi() con()
	if HCoreUtils.IsNull(p) then dung('bảng đội hình đã bị đóng') end
	if p.m_PanelFormation:CountHeroInFormation() == 0 then      -- chi tu xep khi doi hinh trong
		p:ButtonQuickSelectClick() doiNguoi() con()
		if p.m_PanelFormation:CountHeroInFormation() == 0 then dung('chưa có tướng trong đội hình') end
	end
	p:ButtonActionClick()
	if not choDen(15, function() return canh() == 'BattleScene' end) then dung('không vào được trận ' .. ten) end
	bao('đang đánh ' .. ten)
	xlua.private_accessible(CS.PopupBattleEnd)
	local e = choDen(300, function()
		if canh() ~= 'BattleScene' then dung('đã rời trận') end
		local n = tim(CS.PopupBattleNext)
		if n then doiNguoi() n:ButtonCloseClick() doi(1) return nil end
		local x = tim(CS.PopupBattleEnd)
		return x and x.m_EnableClose and x
	end)
	if not e then dung('trận kéo dài quá 5 phút') end
	local thang = e.m_GoFrameWin.activeInHierarchy
	doiNguoi()
	if canh() ~= 'BattleScene' then return thang end
	e:ButtonCloseClick()
	choDen(15, function() return canh() ~= 'BattleScene' end)
	doi(1)
	return thang
end

local function conO() if canh() ~= 'CampaignScene' then dung('đã rời màn vượt ải') end end
function M.motAi()          -- danh 1 ai. true = thang
	local id = capAi()
	bao('vào ải ' .. tenAi(id))
	local c = choDen(20, function() return canh() == 'CampaignScene' and tim(CS.CampaignScene) end)
	if not c then dung('đã rời màn vượt ải') end
	doiNguoi() conO() dongBang() conO()
	xlua.private_accessible(CS.CampaignScene)
	local can, cap = c.m_RequirePlayerLevel or 0, ctx().m_PlayerLevel
	if can > cap then dung('ải ' .. tenAi(id) .. ' cần cấp ' .. string.format('%d', can)) end
	local p = tim(CS.PopupFormation)
	if not p then
		c:ButtonBattleClick()
		p = choDen(8, function() return tim(CS.PopupFormation) end)
		if not p then dung('game chưa cho đánh ải ' .. tenAi(id)) end
	end
	local thang = danhTran(p, 'ải ' .. tenAi(id), conO)
	-- het dao: game mo ban do, bam quay lai de ve man ai
	local m = canh() == 'CampaignMapScene' and tim(CS.CampaignMapScene)
	if m then doi(3) dongBang() m:ButtonBackClick() end
	return thang
end

-- viec chung giua 2 tran: nhan qua toi gio, roi danh 1 tran; dung khi KC giam hoac thua 2 lan lien tiep
local function vong(mot, noiThua)
	local gem, thua = ctx().m_Gem, 0
	while M.ai do
		local ten, fn = nil, nil
		if M.auto and not job then ten, fn = M.denHan() end
		if fn then M.run(ten, fn) end
		while job do doi(0.5) end
		if mot() then thua, M.aiQua = 0, M.aiQua + 1 else thua = thua + 1 end
		if ctx().m_Gem < gem then dung('kim cương bị giảm') end
		gem = ctx().m_Gem
		if thua >= 2 then dung('thua ' .. noiThua() .. ' 2 lần. Nâng tướng rồi bật lại') end
	end
end
function M.vongAi()
	if canh() ~= 'CampaignScene' then
		CS.UnityEngine.SceneManagement.SceneManager.LoadScene('CampaignScene')
		doi(2)
	end
	vong(M.motAi, function() return 'ải ' .. tenAi(capAi()) end)
end

-- ==== auto leo Dau Than Don (TowerNewScene, tab 1): cung cach bam nut nhu auto ai. Het luot thi dung, KHONG mua luot ====
local MAN_DAU = 'TowerNewScene'
local function conDau() if canh() ~= MAN_DAU then dung('đã rời màn Đậu Thần') end end
local function manDau()      -- man Dau Than da nhan du lieu luot danh, dang o tab Don
	local s = choDen(20, function()
		if canh() ~= MAN_DAU then return end
		local x = tim(CS.TowerNewScene)
		return x and x._gotStatusTowerOpen and x
	end)
	if not s then dung(canh() == MAN_DAU and 'máy chủ chưa trả số lượt đánh' or 'đã rời màn Đậu Thần') end
	if s._currentTabBtnId ~= 1 then
		doiNguoi() conDau()
		s:OnTabButtonClicked(1)
		if not choDen(8, function() return canh() ~= MAN_DAU or s._currentTabBtnId == 1 end) then dung('chưa về được tab Đậu Thần Đơn') end
		conDau()
	end
	return s
end
function M.motDau()         -- danh 1 tang. true = thang
	xlua.private_accessible(CS.TowerNewScene)
	manDau() doiNguoi() conDau() dongBang() conDau()
	local s = manDau()
	local d = s.m_Tower1Data
	local tang, luot = d.m_CurrentLevelId, d.m_NumberAtkLeft
	M.dauTang = tang
	if luot <= 0 then dung('hết lượt đánh, đang ở tầng ' .. string.format('%d', tang) .. '. Chờ game hồi lượt rồi bật lại') end
	bao('vào tầng ' .. string.format('%d, còn %d lượt', tang, luot))
	local p = tim(CS.PopupFormation)
	if not p then
		s:ButtonFightClick()
		p = choDen(8, function() return tim(CS.PopupFormation) end)
		if not p then dung('game chưa cho đánh tầng ' .. string.format('%d', tang)) end
	end
	return danhTran(p, 'tầng ' .. string.format('%d', tang), conDau)
end
function M.vongDau()
	if canh() ~= MAN_DAU then
		if IsGateLocked and IsGateLocked('VoHanThanhDe') then
			local c = GetMissingCampaign and GetMissingCampaign(20)
			dung('game chưa mở Đậu Thần' .. (c and ', cần tới ải ' .. tenAi(c) or ''))
		end
		CS.UnityEngine.SceneManagement.SceneManager.LoadScene(MAN_DAU)
		doi(2)
	end
	vong(M.motDau, function() return 'tầng ' .. string.format('%d', M.dauTang) end)
end

function M.tatAi(vi)
	bao(vi .. '. Đã qua ' .. string.format('%d', M.aiQua) .. (M.ai == 'dau' and ' tầng.' or ' ải.'))
	ai, M.ai = nil, false
end
local function bat(viec, vong)
	if M.ai then
		local cu = M.ai
		M.tatAi('đã tắt')
		if cu == viec then return end      -- bam nut kia thi doi viec
	end
	local sc = canh()
	if sc:find('Login') or (ctx().m_PlayerLevel or 0) <= 0 then M.aiMsg = TEN[viec] .. 'vào game xong mới bật được.' return end
	if sc:find('Battle') then M.aiMsg = TEN[viec] .. 'đánh xong trận này rồi bật.' return end
	M.ai, M.aiQua, aiWait = viec, 0, 0
	bao('bắt đầu...')
	ai = coroutine.create(vong)
end
function M.CMD.ai() bat('ai', function() M.vongAi() end) end
function M.CMD.dau() bat('dau', function() M.vongDau() end) end
function M.aiTick(dt)
	if not ai then return end
	aiWait = aiWait - dt
	if aiWait > 0 then return end
	local co = ai
	local ok, e = coroutine.resume(co)
	if ai ~= co then return end
	if not ok then
		if type(e) == 'table' and e.dung then M.tatAi('dừng, ' .. e.dung)
		else M.log('LOI auto ai: ' .. tostring(e)) M.tatAi('dừng vì lỗi') end
	elseif coroutine.status(co) == 'dead' then M.tatAi('đã tắt') end
end

-- ==== tang toc / tat hieu ung / phan hoi nhanh. Lua chon luu o tht_cfg.txt ====
M.cfg = { spd = 1, fx = 0, fast = 0, h1 = 0, h2 = 0 }      -- h1, h2: cai dat an hieu ung cua nguoi choi truoc khi bat fx
do
	local f = io.open(DIR .. 'tht_cfg.txt', 'r')
	if f then for k, v in f:read('a'):gmatch('(%w+)=(%d+)') do M.cfg[k] = tonumber(v) end f:close() end
end
local function luu()
	local f = io.open(DIR .. 'tht_cfg.txt', 'w')
	if f then for k, v in pairs(M.cfg) do f:write(k, '=', string.format('%d', v), '\n') end f:close() end
end

-- Toc do = it nhat x spd. Dang dung hinh (0) hoac game tu chay nhanh hon thi de yen.
local goc = 1                                              -- toc do game tu dat, de tra lai khi tat
function M.toc(sc)
	local T = CS.UnityEngine.Time
	local ts, want = T.timeScale, sc:find('Login') and 1 or M.cfg.spd
	if ts <= 0 then return end
	if M.daToc and (want <= 1 or M.daToc ~= want) then
		if ts == M.daToc then T.timeScale = goc ts = goc end
		M.daToc = nil
	end
	if want > 1 and ts < want then goc = ts T.timeScale = want M.daToc = want end
	-- hoat canh bang / nut: x3, khong cong don voi tang toc; trong tran de nguyen cho khop chieu
	local D = CS.DG.Tweening.DOTween
	local d = 1
	if M.cfg.fast == 1 and not sc:find('Battle') and not sc:find('Login') then d = math.max(1, 3 / T.timeScale) end
	if math.abs(D.timeScale - d) > 0.01 and (d > 1 or M.daNhanh) then D.timeScale = d end
	M.daNhanh = d > 1
end

-- An hat hieu ung ngoai tran (chi tat phan ve, khong dung logic). Trong tran dung cai dat co san cua game.
local an = {}
function M.hieuUng(sc)
	if M.cfg.fx ~= 1 or sc:find('Battle') then return end
	local U = CS.UnityEngine
	local a = U.Object.FindObjectsOfType(typeof(U.ParticleSystem))
	for i = #an, 1, -1 do if HCoreUtils.IsNull(an[i]) then table.remove(an, i) end end
	for i = 0, a.Length - 1 do
		local x = a[i]:GetComponent(typeof(U.Renderer))
		if not HCoreUtils.IsNull(x) and x.enabled then x.enabled = false an[#an + 1] = x end
	end
end
function M.CMD.fx()
	local c, V = M.cfg, CS.BattleViewSetting
	c.fx = 1 - c.fx
	if c.fx == 1 then
		c.h1, c.h2 = V.HideEffect and 1 or 0, V.HideSkillEffect and 1 or 0
		V.HideEffect = true V.HideSkillEffect = true
		M.msg = 'Đã giảm hiệu ứng.'
	else
		V.HideEffect = c.h1 == 1 V.HideSkillEffect = c.h2 == 1
		for _, x in ipairs(an) do if not HCoreUtils.IsNull(x) then x.enabled = true end end
		an = {}
		M.msg = 'Đã hiện lại hiệu ứng.'
	end
	luu()
end
function M.CMD.spd() M.cfg.spd = M.cfg.spd % 3 + 1 M.msg = 'Tốc độ x' .. string.format('%d', M.cfg.spd) luu() end
function M.CMD.fast() M.cfg.fast = 1 - M.cfg.fast M.msg = M.cfg.fast == 1 and 'Đã bật phản hồi nhanh.' or 'Đã tắt phản hồi nhanh.' luu() end

local function so(n)      -- 1234567 -> 1.234.567
	local t = tostring(n):reverse():gsub('(%d%d%d)', '%1.'):reverse():gsub('^%.', '')
	return t
end
function M.state()
	local c = ctx()
	local scene = CS.UnityEngine.SceneManagement.SceneManager.GetActiveScene().name
	local t = { 'scene=' .. tostring(scene) }
	if scene ~= 'LoginScene' and c.m_PlayerLevel ~= nil and c.m_PlayerLevel > 0 then
		t[#t + 1] = 'info=Cấp ' .. tostring(c.m_PlayerLevel) .. ' · Vàng ' .. so(c.m_Gold) .. ' · KC ' .. so(c.m_Gem)
	end
	t[#t + 1] = 'auto=' .. (M.auto and 1 or 0)
	for _, k in ipairs { 'spd', 'fx', 'fast' } do t[#t + 1] = k .. '=' .. string.format('%d', M.cfg[k]) end
	if M.aiMsg then t[#t + 1] = 'aimsg=' .. M.aiMsg end
	t[#t + 1] = 'msg=' .. M.msg
	-- nut khai bao tu Lua: nut=<lenh>|<1 = xanh>|<chu>. Them nut moi chi can sua Lua (APK tu 0.5.0)
	for _, n in ipairs { { 'ai', 'Auto ải' }, { 'dau', 'Auto Đậu Thần' } } do
		local co = M.ai == n[1]
		t[#t + 1] = 'nut=' .. n[1] .. '|' .. (co and 1 or 0) .. '|' .. n[2] .. ': ' .. (co and 'BẬT' or 'TẮT')
	end
	return table.concat(t, '\n')
end

local tCmd, tState, tToc, tFx, last = 0, 0, 0, 0, nil
function M.tick(dt)
	tCmd, tState, tToc, tFx = tCmd + dt, tState + dt, tToc + dt, tFx + dt
	if tToc > 0.2 then tToc = 0 safe('toc', M.toc, canh()) end
	if tFx > 2 then tFx = 0 safe('hieu ung', M.hieuUng, canh()) end
	if job then
		waitT = waitT - dt
		if waitT <= 0 then coroutine.resume(job) if coroutine.status(job) == 'dead' then job = nil end end
	end
	safe('ai', M.aiTick, dt)
	if tCmd > 0.1 then
		tCmd = 0
		local f = io.open(DIR .. 'tht_cmd.txt', 'r')
		if f then
			local s = f:read('a') f:close() os.remove(DIR .. 'tht_cmd.txt')
			local k, a = s:match('^(%w+)%s*(.*)$')
			M.log('CMD ' .. tostring(k))
			if k and M.CMD[k] then safe('cmd ' .. k, M.CMD[k], a) tState, tToc, tFx = 9, 9, 9 end
		end
	end
	if tState > 1 then
		tState = 0
		if os.time() ~= M.giay then M.giay = os.time() safe('auto', M.autoTick) end
		local s = safe('state', M.state)
		if s and s ~= last then
			last = s
			local f = io.open(DIR .. 'tht_state.txt', 'w')
			if f then f:write(s) f:close() end
		end
	end
end

-- moc vao HLuaSystem: bat luc no khai bao Update / ProcessKEvents (goi ham goc truoc, loi cua mod khong lam hong game)
META.__newindex = function(t, k, v)
	if t == ENV and k == 'Update' and type(v) == 'function' then
		local up = v
		v = function() up() safe('tick', M.tick, CS.UnityEngine.Time.unscaledDeltaTime) end
	elseif t == ENV and k == 'ProcessKEvents' and type(v) == 'table' then
		local ev = v.ProcessKEvent
		v.ProcessKEvent = function(self, id, data) ev(self, id, data) safe('event', M.event, id, data) end
	end
	rawset(t, k, v)
end
M.log('nap xong ' .. M.VER)
