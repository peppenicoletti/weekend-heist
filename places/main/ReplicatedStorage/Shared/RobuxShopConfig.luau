--!strict
-- RobuxShopConfig (Agent B, 2026-11-19, record B-2026-11-19-robux-shop-zone; catalogue, sections and layout by Agent A,
-- 2026-11-19, record A-2026-11-19-robux-shop-layout): the products of the lobby's Robux shop.
-- User 2026-11-19 (B): "al momento non è presente niente a pagamento ma predisponilo perche successivamente lo aggiungeremo".
-- User 2026-11-19 (A): the shop laid out like the shops of the genre's most popular games: one scrolling page with side
-- tabs, a starter pack in the featured banner, the genre's catalogue (passes, 4 token packs, 4 gem packs, 2x boosts), no
-- gift buttons yet. 2026-11-20: passes 2x MONEY, AUTO SELL, INSTANT BURN; no stud texture in the window. The window is built in Edit by FolkStudUI.robuxShop from this module; MainMenu/LobbyHud fills it.
-- Nothing is for sale yet: every product has Id = 0 and Enabled = false, so the window shows COMING SOON and the server
-- never opens a purchase prompt.
--
-- To put a product on sale:
--   1. Create it on the Creator Dashboard (a Game Pass for Kind "Pass"; a Developer Product for "Product" and "Boost").
--   2. Put its id in Id and set Enabled = true. The price is read from Roblox (MarketplaceService:GetProductInfo), so it
--      is never written here. The packs' "+N% MORE" and BEST VALUE labels are computed from Grant and the live prices
--      (never typed), so a row of packs should give more per Robux as it grows (Studio warns when it does not).
--   3. Passes work at once: Roblox remembers who owns them. RobuxShopService sets the player attribute "Pass_<Key>" = true,
--      and the game reads that attribute to give the perk (to be wired per pass, the starter pack's contents too).
--   4. Products and Boosts need saved player data first (DataStore + a record of every PurchaseId), or a player loses
--      what they paid for when they leave. Until then ReceiptsReady stays false and RobuxShopService does not take
--      MarketplaceService.ProcessReceipt.
--   5. A new item, a renamed text or a new section shows after the window is rebuilt in Edit (FolkStudUI.robuxShop);
--      Id, Enabled and prices need no rebuild.
-- Rules for paid items (Roblox 2026): no paid random items without shown odds; say clearly what each product gives.
-- Honest labels only: Tag and Pill are plain true facts ("NEW!", "ONE TIME OFFER" for a pass, which Roblox sells once);
-- "MOST POPULAR" only once the sales say so; no timers or old prices here (a limited offer needs a server-kept end).
-- The names, texts, lines and amounts below are EXAMPLES chosen by Agent A (2026-11-19): decide them before selling.
-- 2026-11-21 (Agent B, record B-2026-11-21-robux-shop-prices-perks): decided with the user. Prices to set on the Creator
-- Dashboard (never written here): STARTER PACK 79, VIP 299, 2x TOKENS 199, 2x MONEY 199, INSTANT BURN 89, AUTO SELL 89,
-- AUTO GRAB 59, BIG BAG 89; token packs 49 / 149 / 399 (600,000 / 2,000,000 / 6,000,000 tokens since 2026-12-22); gem packs 49 / 149 / 399 /
-- 799; boosts 49 / 89 / 149.
-- The effects are wired in ServerScriptService/Systems/ShopPerks. Token packs give a fixed Grant.Tokens (user 2026-11-21:
-- "togli le robe dei minuti e alza i token"; they were minutes of the heist's income) and are sold in the heist only. ReceiptsReady: PlayerData records every PurchaseId with its grant (GrantPurchase).
-- 2026-11-21 (Agent B, record B-2026-11-21-robux-shop-create-on-roblox): created on Roblox through Open Cloud on the
-- user's "Sì, creali" (universe 10775919550, regional pricing off, the shop basket as a temporary icon). All 8 passes
-- and 10 products are on sale here.

export type Kind = "Pass" | "Product" | "Boost"
export type Item = {
	Key: string, -- stable name, used in attributes and saved data; never rename once sold
	Kind: Kind,
	Section: string, -- the RobuxShopConfig.Sections key of the row it shows in
	Name: string,
	Text: string, -- one line under the name ("" for packs and boosts: their amount says it)
	Icon: string, -- ReplicatedStorage.UiIcons attribute name, or "star" (FolkStudUI.ART.star)
	Color: string?, -- FolkStudUI.COLOR palette name of its card (passes and featured offers)
	Lines: { string }?, -- what a featured offer gives, one line each (3 at most)
	Pill: string?, -- a featured offer's plate over its price
	Tag: string?, -- a small label on the card's corner
	Id: number, -- Roblox Game Pass id or Developer Product id; 0 = not created yet
	Enabled: boolean,
	Grant: { [string]: any }?, -- what it gives (read by the grant code later), e.g. { Gems = 100 }; packs show Tokens / Gems
	OffSale: boolean?, -- (A, 2026-11-24) a pass no longer sold: not in the shop, never prompted, its owners keep it
	Includes: { string }?, -- (A, 2026-11-24) a bundle pass: the pass keys it gives (Shared/ShopPrice.HasPass)
	-- (B, 2026-12-08, record B-2026-12-08-starter-pack-auto-grab) pass keys this pass also gives as one of its perks
	-- (Shared/ShopPrice.HasPass; RobuxShopService sets their Pass_<Key>). Not a bundle like Includes: no SAVE tag, no
	-- "you own every pass in it" refusal, and it is still offered to players who own those passes.
	Gives: { string }?,
	-- (A, 2026-12-13, record A-2026-12-13-token-pass-levels) TOKEN LEVELS: Levels = the level passes a card sells, in
	-- order; a level pass's Family (that card's key), Level (1..5) and Art (its Roblox pass icon)
	Levels: { string }?,
	Family: string?,
	Level: number?,
	Art: string?,
}
export type Section = { Key: string, Title: string, Tab: string, Icon: string, Color: string, Layout: string }

local RobuxShopConfig = {}

-- false until player data is saved (see step 4)
RobuxShopConfig.ReceiptsReady = true -- (B, 2026-11-21) PlayerData.GrantPurchase saves each grant with its PurchaseId

-- the page's sections, top to bottom, and their side tabs (Color: FolkStudUI.COLOR palette name). Layout: "Offer" (the
-- featured banner), "Grid" (two cards a row), "Ladder" (one row of packs, smallest first, with the computed value labels),
-- "Row" (one row of cards)
RobuxShopConfig.Sections = {
	{ Key = "Featured", Title = "", Tab = "OFFER", Icon = "star", Color = "lime", Layout = "Offer" },
	{ Key = "Passes", Title = "GAME PASSES", Tab = "PASSES", Icon = "upgrade", Color = "hudShop", Layout = "Grid" },
	{ Key = "Tokens", Title = "TOKEN PACKS", Tab = "TOKENS", Icon = "token", Color = "amber", Layout = "Ladder" },
	{ Key = "Gems", Title = "GEM PACKS", Tab = "GEMS", Icon = "gem", Color = "hudBlue", Layout = "Ladder" },
	{ Key = "Boosts", Title = "2x BOOSTS", Tab = "BOOSTS", Icon = "clock", Color = "hudPurple", Layout = "Row" },
} :: { Section }
-- the featured banner shows the first of these the player does not own (all owned: the last one, as OWNED)
RobuxShopConfig.Featured = { "StarterPack", "HighRoller", "VIP" } -- (A, 2026-11-24) HIGH ROLLER before VIP

RobuxShopConfig.Items = {
	-- featured: a once-per-player bundle, sold as a Game Pass (Roblox sells a pass only once)
	-- (B, 2026-12-07, record B-2026-12-07-starter-pack-kit) + the Lucky Die and the Gym Duffel for the next heist only
	-- (B, 2026-12-08, record B-2026-12-08-starter-pack-auto-grab; user: "nello starter pack aumenta il prezzo dello starter
	-- pack da 79 a 99 pero aggiungi anche l'auto grab") + AUTO GRAB forever (Gives: owning the pack counts as owning AUTO
	-- GRAB, so it also reaches those who bought the pack before); price on Roblox 99 (was 79). Same day (users: "rimuovi
	-- dallo starter pack il nametag e anche il VIP"; "mostra ... l'ordine di importanza le cose non a caso"): no STARTER
	-- name tag any more (ShopPerks), and every text lists the contents by importance: AUTO GRAB forever, 2x tokens 1 h
	-- (149 R$ on its own), 100 gems, the one-heist Lucky Die + Gym Duffel. Then (user: "non scrivere next heist: lucky die
	-- etc.. scrivi, START WITH: lucky die and gym duffel for 1 game") the kit reads START WITH ... FOR 1 GAME.
	{ Key = "StarterPack", Kind = "Pass", Section = "Featured", Name = "STARTER PACK", Text = "Auto Grab forever, 2x tokens 1 h, 100 gems, start with Lucky Die + Gym Duffel for 1 game", Icon = "vault", Color = "gold",
		Tag = "NEW!", Pill = "ONE TIME OFFER", Lines = { "AUTO GRAB FOREVER", "2x TOKENS for 1 hour", "100 GEMS", "START WITH: LUCKY DIE AND GYM DUFFEL FOR 1 GAME" }, Id = 2093843193, Enabled = true,
		Grant = { Gems = 100, BoostMinutes = 60 }, Gives = { "AutoGrab" } },
	-- passes (forever); VIP, DoubleTokens and BigBag are B's first three. User 2026-11-20: "aggiungi il gamepass dei soldi
	-- doppi, autosell, instantburn" (2x MONEY doubles the cash grabbed, $; 2x TOKENS stays). Their perks are not wired yet.
	-- (Agent A, 2026-11-24, record A-2026-11-24-pass-recommendation-card; user: research the genre's pass lineups and apply
	-- them) the PASSES grid in this order: two big cards, then rows of three. 2x MONEY went into 2x TOKENS and INSTANT BURN
	-- into AUTO BURN (key AutoSell): both are OffSale (never offered, never prompted) and keep their perks for owners.
	-- New: FAST LEGS (+30% walk), 2x GEMS (gems earned in play x2, never bought ones), HIGH ROLLER (every pass, Featured).
	-- Created / updated on Roblox through Open Cloud on the user's OK (2026-11-24): new icons for every pass, names and
	-- descriptions matching the perks, 2x MONEY and INSTANT BURN off sale. Prices on Roblox: VIP 349, 2x TOKENS 249, AUTO BURN 199, BIG BAG 79, AUTO GRAB 99, FAST LEGS 99, 2x GEMS 49, HIGH ROLLER 649.
	-- (B, 2026-12-07, record B-2026-12-07-vip-description; user: "nella descrizione del vip ... tutto ... pero la targhetta non la
	-- mettiamo, metti anche queste descrizione nei pop up in game") Text names every perk but the tag (the tag stays in the game;
	-- since 2026-12-08, record B-2026-12-08-starter-pack-auto-grab, there is no VIP tag in the game either)
	-- (B, 2026-12-07, record B-2026-12-07-vip-duffel-texts) + the Gym Duffel the VIP now starts every heist with
	{ Key = "VIP", Kind = "Pass", Section = "Passes", Name = "VIP", Text = "20% off gear, a free maxed skill branch, Lucky Die + Gym Duffel", Icon = "star", Color = "purple",
		Pill = "FOREVER", Lines = { "20% OFF ALL EQUIPMENT", "A SKILL BRANCH MAXED FREE", "START WITH LUCKY DIE + GYM DUFFEL" }, Id = 2096881021, Enabled = true },
	-- (A, 2026-12-13, record A-2026-12-13-token-pass-levels; user: "reworkare come funziona il gamepass del x2 token, voglio
	-- che funzioni ad upgrade ... 5 upgrade totali", design and mockups approved) TOKEN LEVELS takes 2x TOKENS' place: 5
	-- passes TokenLv1-5 (below), x1.2 / x1.4 / x1.6 / x1.8 / x2 tokens, 49 / 59 / 69 / 79 / 99 Robux. The level is the
	-- number of level passes owned (Shared/ShopPrice.TokenLevel), so one bought out of order on the game's page still adds
	-- +0.2x; the game prompts only the next one (RobuxShopService, PassSpotService). This card is never prompted itself
	-- (Id 0): "Buy" with its key buys the next level. 2x TOKENS is retired below, its owners keep x2 (all 5 levels).
	{ Key = "TokenLevels", Kind = "Pass", Section = "Passes", Name = "TOKEN LEVELS", Text = "Up to 2x tokens forever", Icon = "tokenBonus", Color = "green", Id = 0, Enabled = true,
		Levels = { "TokenLv1", "TokenLv2", "TokenLv3", "TokenLv4", "TokenLv5" } },
	{ Key = "AutoSell", Kind = "Pass", Section = "Passes", Name = "AUTO BURN", Text = "A full bag sells itself anywhere and burns at once", Icon = "fire", Color = "orange", Id = 2096117114, Enabled = true },
	{ Key = "BigBag", Kind = "Pass", Section = "Passes", Name = "BIG BAG", Text = "Every bag holds twice as much", Icon = "bagUpgrade", Color = "hudBlue", Id = 2093807097, Enabled = true },
	{ Key = "AutoGrab", Kind = "Pass", Section = "Passes", Name = "AUTO GRAB", Text = "Cash near you flies into your bag", Icon = "magnet", Color = "hudShop", Id = 2097106962, Enabled = true },
	{ Key = "FastLegs", Kind = "Pass", Section = "Passes", Name = "FAST LEGS", Text = "Walk 30% faster", Icon = "shoe", Color = "hudBlue", Tag = "NEW!", Id = 2102236258, Enabled = true },
	{ Key = "DoubleGems", Kind = "Pass", Section = "Passes", Name = "2x GEMS", Text = "Double the gems you earn", Icon = "gem", Color = "hudPurple", Tag = "NEW!", Id = 2098721146, Enabled = true },
	-- the bundle (Featured): every pass above; a player who owns some gets no refund for them (the description says so)
	{ Key = "HighRoller", Kind = "Pass", Section = "Featured", Name = "HIGH ROLLER", Text = "Every game pass in one", Icon = "chipCase", Color = "gold",
		-- (A, 2026-12-13) the 5 TOKEN LEVELS passes in place of 2x TOKENS (its "SAVE N%" follows from the live prices)
		-- (B, 2026-12-16, record B-2026-12-15-classes) + the +1 CLASS SLOT (user's choice: HIGH ROLLER includes it), given
		-- through Gives, not Includes (review): its "SAVE N%" stays over the 11 passes above and owners of those 11 are not
		-- offered HIGH ROLLER again for the 99 R$ slot alone. "+ 6 MORE" counts it.
		Lines = { "EVERY GAME PASS", "VIP, MAX TOKENS (2X) + 6 MORE" }, Includes = { "VIP", "TokenLv1", "TokenLv2", "TokenLv3", "TokenLv4", "TokenLv5", "AutoSell", "BigBag", "AutoGrab", "FastLegs", "DoubleGems" },
		Gives = { "ClassSlot" },
		Id = 2098523128, Enabled = true },
	-- off sale since 2026-11-24 (kept for their owners: ownership is still checked and the perks still work)
	{ Key = "DoubleMoney", Kind = "Pass", Section = "Passes", Name = "2x MONEY", Text = "Your deposits pay double tokens", Icon = "cash2", Color = "lime", Id = 2095745216, Enabled = true, OffSale = true },
	{ Key = "InstantBurn", Kind = "Pass", Section = "Passes", Name = "INSTANT BURN", Text = "Your cash burns in an instant", Icon = "fire", Color = "red", Id = 2097286942, Enabled = true, OffSale = true },
	-- (A, 2026-12-13, record A-2026-12-13-token-pass-levels) off sale in the game since TOKEN LEVELS: its owners have every
	-- level (Gives), so they keep x2 tokens
	{ Key = "DoubleTokens", Kind = "Pass", Section = "Passes", Name = "2x TOKENS", Text = "Double tokens forever", Icon = "tokenBonus", Color = "green", Id = 2096773070, Enabled = true, OffSale = true,
		Gives = { "TokenLv1", "TokenLv2", "TokenLv3", "TokenLv4", "TokenLv5" } },
	-- the 5 TOKEN LEVELS passes (created through Open Cloud on the user's OK, 2026-12-13, on sale; on Roblox "Tokens Lv1:
	-- 1.2x Tokens Forever" .. "Tokens Lv5: 2x Tokens Forever"; icons: game repo assets/ui/pass_icons/Pass_TokenLv1-5.png,
	-- build_token_level_icons.py). Section TokenLevels is no shop row: the TokenLevels card sells them, in order.
	{ Key = "TokenLv1", Kind = "Pass", Section = "TokenLevels", Name = "TOKENS LV 1", Text = "1.2x tokens forever", Icon = "tokenBonus", Color = "green", Id = 2122355752, Enabled = true, Family = "TokenLevels", Level = 1, Art = "rbxassetid://115320881368547" },
	{ Key = "TokenLv2", Kind = "Pass", Section = "TokenLevels", Name = "TOKENS LV 2", Text = "1.4x tokens forever", Icon = "tokenBonus", Color = "green", Id = 2121972037, Enabled = true, Family = "TokenLevels", Level = 2, Art = "rbxassetid://76940832463736" },
	{ Key = "TokenLv3", Kind = "Pass", Section = "TokenLevels", Name = "TOKENS LV 3", Text = "1.6x tokens forever", Icon = "tokenBonus", Color = "green", Id = 2122116118, Enabled = true, Family = "TokenLevels", Level = 3, Art = "rbxassetid://91882057825536" },
	{ Key = "TokenLv4", Kind = "Pass", Section = "TokenLevels", Name = "TOKENS LV 4", Text = "1.8x tokens forever", Icon = "tokenBonus", Color = "green", Id = 2122133878, Enabled = true, Family = "TokenLevels", Level = 4, Art = "rbxassetid://72621802408956" },
	{ Key = "TokenLv5", Kind = "Pass", Section = "TokenLevels", Name = "TOKENS LV 5", Text = "2x tokens forever", Icon = "tokenBonus", Color = "green", Id = 2121942156, Enabled = true, Family = "TokenLevels", Level = 5, Art = "rbxassetid://120062049596838" },
	-- token packs (used up), smallest first: a fixed number of tokens (B, 2026-11-21, record B-2026-11-21-token-packs-fixed;
	-- 49 / 149 / 399 Robux; more per Robux as they grow); sold in the heist only, where tokens live. (The 4th pack, VAULT LOAD, was dropped before anything was sold.)
	-- (A, 2026-12-22, record A-2026-12-22-monetization; user: "Alzali") 600k / 2M / 6M, were 85k / 340k / 1.2M: 85k for 49
	-- was less than the INSTANT Vacuum (a 504,500-token tool, 25 Robux). StarterGui/WH_LobbyRobux's cards carry the same numbers.
	{ Key = "TokenPack", Kind = "Product", Section = "Tokens", Name = "HANDFUL", Text = "", Icon = "token", Id = 3734167183, Enabled = true, Grant = { Tokens = 600000 } }, -- was 85,000; taller mountain (A 2026-11-22): x1.37, was 50,000;  mountain x2 (Agent A 2026-11-21: every price x2, was 25,000)
	{ Key = "TokenPack2", Kind = "Product", Section = "Tokens", Name = "STACK", Text = "", Icon = "token", Id = 3734167226, Enabled = true, Grant = { Tokens = 2000000 } }, -- was 340,000; x1.37 (2026-11-22), was 200,000; was 100,000
	{ Key = "TokenPack3", Kind = "Product", Section = "Tokens", Name = "BRIEFCASE", Text = "", Icon = "token", Id = 3734167235, Enabled = true, Grant = { Tokens = 6000000 } }, -- was 1,200,000; x1.37 (2026-11-22), was 700,000; was 350,000
	-- gem packs (used up), smallest first (B, 2026-11-21; 49 / 149 / 399 / 799 Robux; 1,300 = one Black Market item)
	{ Key = "GemPack", Kind = "Product", Section = "Gems", Name = "POUCH", Text = "", Icon = "gem", Id = 3734167243, Enabled = true, Grant = { Gems = 60 } },
	{ Key = "GemPack2", Kind = "Product", Section = "Gems", Name = "BAG", Text = "", Icon = "gem", Id = 3734167280, Enabled = true, Grant = { Gems = 200 } },
	{ Key = "GemPack3", Kind = "Product", Section = "Gems", Name = "CHEST", Text = "", Icon = "gem", Id = 3734167288, Enabled = true, Grant = { Gems = 600 } },
	{ Key = "GemPack4", Kind = "Product", Section = "Gems", Name = "VAULT", Text = "", Icon = "gem", Id = 3734167294, Enabled = true, Grant = { Gems = 1300 } },
	-- boosts (used up, timed); "Boost" is B's
	{ Key = "Boost15", Kind = "Boost", Section = "Boosts", Name = "2x TOKENS", Text = "", Icon = "clock", Id = 3734167340, Enabled = true, Grant = { Multiplier = 2, Minutes = 15 } },
	{ Key = "Boost", Kind = "Boost", Section = "Boosts", Name = "2x TOKENS", Text = "", Icon = "clock", Id = 3734167351, Enabled = true, Grant = { Multiplier = 2, Minutes = 30 } },
	{ Key = "Boost60", Kind = "Boost", Section = "Boosts", Name = "2x TOKENS", Text = "", Icon = "clock", Id = 3734167363, Enabled = true, Grant = { Multiplier = 2, Minutes = 60 } },
	-- (B, 2026-11-28, record B-2026-11-28-spin-wheel) one spin of the lobby's LUCKY WHEEL (Shared.WheelConfig), sold at the
	-- wheel only: "Wheel" is not a section of the shop window. Created through Open Cloud on the user's request (49 R$).
	-- Prompted only when PolicyService allows paid random items (player attribute WheelPaid, WheelService).
	{ Key = "WheelSpin", Kind = "Product", Section = "Wheel", Name = "WHEEL SPIN", Text = "One spin of the PRIZE WHEEL", Icon = "ticket", Id = 3737379437, Enabled = true, Grant = { Spins = 1 } },
	-- (Agent A, 2026-11-29, record A-2026-11-29-robux-revive) REVIVE: back up where you fell (full health, the bag kept, a
	-- 5 s shield), offered only while knocked out (Systems/ReviveShop, StarterPlayerScripts/ReviveClient): "Revive" is not
	-- a section of the shop window. Created through Open Cloud (25 R$, regional pricing off). A receipt becomes a saved
	-- revive (PlayerData ReviveCredit), used at once while knocked out, else at the next knock-out.
	{ Key = "Revive", Kind = "Product", Section = "Revive", Name = "REVIVE", Text = "Back up where you fell", Icon = "heart", Id = 3737570216, Enabled = true, Grant = { Revive = 1 } },
	-- (Agent A, 2026-12-04, record A-2026-12-03-eight-item-list, item 7; user: "add slot for max tool", 15 Robux, 60 s)
	-- MAX TOOL: the JACKPOT GAUNTLET in hand for 60 s, sold from its own hotbar slot (StarterPlayerScripts/MaxToolClient,
	-- Systems/MaxToolShop): "MaxTool" is not a section of the shop window. Prompted only in a running heist, not in the
	-- tutorial, not to an owner of the JACKPOT GAUNTLET, not while one runs. Created through Open Cloud on the user's OK
	-- (15 R$, icon 102595937153315). A receipt becomes a saved MAX TOOL (PlayerData MaxToolCredit), started at once when
	-- the player can use it, else kept for the slot's USE. (A, 2026-12-11, record A-2026-12-11-maxtool-unlimited-bag-funnels)
	-- while it runs the bag has no limit (Systems/MaxToolShop, LoopState.SetBagUnlimited).
	{ Key = "MaxTool", Kind = "Product", Section = "MaxTool", Name = "MAX TOOL", Text = "The JACKPOT GAUNTLET and no bag limit for 60 seconds", Icon = "gauntlet", Id = 3739618637, Enabled = true, Grant = { MaxTool = 1 } },
	-- (Agent A, 2026-12-13, record A-2026-12-13-throwable-slot; user: a cheap throwable in hotbar slot 3, "Sì, procedi")
	-- PIGGY POP: thrown at the cash pile, it takes every item within 10 studs of where it pops, whatever the tool and the
	-- bag's room (Systems/PiggyPopShop, StarterPlayerScripts/PiggyPopClient): "PiggyPop" is not a section of the shop
	-- window. 5 R$ for one throw; a receipt becomes a saved throw (PlayerData PiggyCredit). Id 0 until the developer
	-- product is created on Roblox on the user's OK.
	{ Key = "PiggyPop", Kind = "Product", Section = "PiggyPop", Name = "PIGGY POP", Text = "Throw it at the cash: it grabs everything where it pops", Icon = "star", Id = 3745176757, Enabled = true, Grant = { Piggy = 1 } },
	-- (Agent B, 2026-12-15, record B-2026-12-15-classes; vault 00 Projects/Weekend Heist/Classes - Design section 4; user:
	-- "+1 slot 99 R$", only the selected slot is active, a spin rerolls only the selected slot) +1 CLASS SLOT: slot 2 of the
	-- lobby CLASSES window (Shared/Classes/ClassConfig.SlotPassKey, Systems/ClassSystem: ShopPrice.HasPass(player,
	-- "ClassSlot")). Sold from the CLASSES window's slot 2 and (2026-12-16, user: "Sì, aggiungila") from a card in the
	-- shop's PASSES grid (Section "Passes": the 3rd place of the second row on PC, after 2x GEMS on the phone list; its
	-- art is the pass icon, UiIcons "classSlot"). It contains no spin, so it is not a paid random item. Created through Open Cloud on the user's yes (2026-12-16): on Roblox "+1 Class Slot:
	-- Keep 2 Classes", id 2123883586, 99 R$, regional pricing off, icon 75320698772785 (WeekendHeist assets/ui/icons/
	-- Pass_ClassSlot.png). HIGH ROLLER gives it (its Gives). Kept OFF SALE on Roblox
	-- until the classes update is published (the live game had no classes yet): put it on sale (isForSale) when publishing.
	{ Key = "ClassSlot", Kind = "Pass", Section = "Passes", Name = "+1 CLASS SLOT", Text = "Keeps a second class. Only the selected class is active. Contains no spins.", Icon = "classSlot", Color = "hudPurple",
		Tag = "NEW!", Id = 2123883586, Enabled = true },
} :: { Item }

RobuxShopConfig.ByKey = {} :: { [string]: Item }
for _, item in RobuxShopConfig.Items do
	RobuxShopConfig.ByKey[item.Key] = item
end

-- on sale: enabled, created on Roblox and not retired
function RobuxShopConfig.OnSale(item: Item): boolean
	return item.Enabled and item.Id > 0 and item.OffSale ~= true
end

-- (B, 2026-12-15, record B-2026-12-15-classes, review fix) HIGH ROLLER is sold as "every game pass" and the user's
-- choice is that it includes the +1 CLASS SLOT: ClassSlot goes on sale only together with "ClassSlot" in HIGH ROLLER's
-- Gives (2026-12-16: Gives, not Includes) or Includes, and its Lines. Put on sale without it, it is kept off sale here (Enabled false; an owner still keeps it:
-- Owned reads the Id only) and the output says why. A warning, never an error: this module is required everywhere.
do
	local cs, hr = RobuxShopConfig.ByKey.ClassSlot, RobuxShopConfig.ByKey.HighRoller
	if cs and hr and RobuxShopConfig.OnSale(cs) and not table.find(hr.Includes or {}, "ClassSlot") and not table.find(hr.Gives or {}, "ClassSlot") then
		cs.Enabled = false
		warn("[RobuxShopConfig] ClassSlot is on sale but HIGH ROLLER does not give it (Gives or Includes): kept off sale until it does (and its Lines say so)")
	end
end

-- (B, 2026-12-17, record B-2026-12-17-update1-gate) UPDATE 1 not released (Shared/ReleaseFlags.Update1 false: every live
-- server and client until the update's publish): the +1 CLASS SLOT is not sold in the game (no prompt, no pass card;
-- ServerScriptService/Update1Gate takes its shop card out) and HIGH ROLLER's line counts the passes without it, as
-- before the classes. Owned still reads the Id, and HIGH ROLLER still gives it, for the day the classes come.
do
	local flags = require(script.Parent:WaitForChild("ReleaseFlags")) :: any
	if not flags.Update1 then
		local cs, hr = RobuxShopConfig.ByKey.ClassSlot, RobuxShopConfig.ByKey.HighRoller :: any
		if cs then
			cs.Enabled = false
		end
		if hr and type(hr.Lines) == "table" and type(hr.Lines[2]) == "string" then
			hr.Lines[2] = (string.gsub(hr.Lines[2], "%+ 6 MORE", "+ 5 MORE"))
		end
	end
end

-- (B, 2026-12-18, record B-2026-12-18-rack-viewer; vault 00 Projects/Weekend Heist/Rack Viewer and Tool Capacity -
-- Design; user 2026-12-18: "aggiungere anche la possibilità di comprare istant degli item utilizzando i robux", and the bags
-- folded into the tools) RACK V2 (Shared/ReleaseFlags.RackV2; off on live and off in Studio unless the ReplicatedStorage
-- attribute DevRackV2 = true is set in Edit before Play). Off: this block does nothing, the shop is exactly as before.
-- On:
--   * INSTANT (Robux, THIS MATCH ONLY): one developer product per tool, "MatchTool_<ToolId>", sold from the rack viewer
--     only (Section "MatchTool" is not a section of the shop window, like MaxTool). It gives that tool, with its capacity,
--     owned for the match being played (Systems/MatchToolShop: the next tool in order only, in a running heist, after
--     the tutorial, a Black Market tool only after its lobby unlock; a receipt with no heist on is kept for the next
--     heist). The CASH BUCKET is never sold. Never rename a key once sold.
--     (B, 2026-12-19, record B-2026-12-18-rack-viewer; user: "aggiungi gli instant buy pure sulle armi") tools AND the
--     armory's weapons: one more product per weapon, "MatchTool_<WeaponId>" (tool and weapon ids never collide), same
--     rules (the next weapon in order, the ROYAL FLUSH only after its Black Market unlock), owned for the match like a
--     weapon bought with tokens (WeaponSystem.GrantInstant).
--     Prices (set on the Creator Dashboard, never written here): LUCKY DIE 15, BILL RAKE 15, BAND MAGNET 25, INDUSTRIAL
--     VACUUM 25, DOMINO CHIP 50, JACKPOT GAUNTLET 49 R$ (created on Roblox 2026-12-19, ids below); BASEBALL BAT 15, CARD
--     FAN 25, CASINO PISTOL 25, ROYAL FLUSH 39 R$ (created on Roblox 2026-12-19 on the user's OK, ids below). A row whose
--     Id is 0 is never prompted, never priced (RobuxShopService).
--   * The perks that promised bags say what they give now (the perks are the same, Systems/ShopPerks): BIG BAG = every
--     tool holds twice as much; VIP and STARTER PACK = the Lucky Die at max CAPACITY (was the Gym Duffel); MAX TOOL = no
--     capacity limit. The pass names and descriptions on Roblox change only on the user's OK (the name stays BIG BAG here
--     until then, so the game and Roblox's purchase window say the same).
RobuxShopConfig.MatchToolPrefix = "MatchTool_"
do
	local flags = require(script.Parent:WaitForChild("ReleaseFlags")) :: any
	if flags.RackV2 then
		local INSTANT = {
			{ Tool = "LuckyDie", Name = "LUCKY DIE", Icon = "handTool", Id = 3747777608 }, -- (B, 2026-12-19) created on Roblox at 15 R$
			{ Tool = "BillRake", Name = "BILL RAKE", Icon = "handTool", Id = 3747777715 }, -- (B, 2026-12-19) created on Roblox at 15 R$
			{ Tool = "BandMagnet", Name = "BAND MAGNET", Icon = "magnet", Id = 3747777726 }, -- (B, 2026-12-19) created on Roblox at 25 R$
			{ Tool = "IndustrialVacuum", Name = "INDUSTRIAL VACUUM", Icon = "handTool", Id = 3747777741 }, -- (B, 2026-12-19) created on Roblox at 25 R$
			{ Tool = "DominoChip", Name = "DOMINO CHIP", Icon = "chipStack", Id = 3747777757 }, -- (B, 2026-12-19) created on Roblox at 50 R$
			{ Tool = "JackpotGauntlet", Name = "JACKPOT GAUNTLET", Icon = "gauntlet", Id = 3747777770 }, -- (B, 2026-12-19) created on Roblox at 49 R$
		}
		-- (A, 2026-12-20, record A-2026-12-20-upgrades-window-rework) Shared/UpgradeHubFlag.On: the CASH BUCKET's
		-- INSTANT too (the UPGRADES window v2 offers every tool not owned); created on Roblox at 5 R$ on the user's OK
		if (require(script.Parent:WaitForChild("UpgradeHubFlag")) :: any).On == true then
			table.insert(INSTANT, 1, { Tool = "CashBucket", Name = "CASH BUCKET", Icon = "bag", Id = 3748941257 })
		end
		for _, t in INSTANT do
			local item: Item = {
				Key = RobuxShopConfig.MatchToolPrefix .. t.Tool, Kind = "Product", Section = "MatchTool", Name = "INSTANT " .. t.Name,
				Text = "The " .. t.Name .. " now, with its capacity. THIS MATCH ONLY", Icon = t.Icon, Id = t.Id, Enabled = true,
				Grant = { MatchTool = t.Tool },
			}
			table.insert(RobuxShopConfig.Items, item)
			RobuxShopConfig.ByKey[item.Key] = item
		end
		-- (B, 2026-12-19, record B-2026-12-18-rack-viewer) the armory's weapons, same rows (Grant.MatchTool = the weapon id)
		local INSTANT_WEAPONS = {
			{ Weapon = "BaseballBat", Name = "BASEBALL BAT", Icon = "skull", Id = 3747800768 }, -- (B, 2026-12-19) created on Roblox at 15 R$
			{ Weapon = "CardFan", Name = "CARD FAN", Icon = "ticket", Id = 3747800789 }, -- (B, 2026-12-19) created on Roblox at 25 R$
			{ Weapon = "CasinoPistol", Name = "CASINO PISTOL", Icon = "fire", Id = 3747800819 }, -- (B, 2026-12-19) created on Roblox at 25 R$
			{ Weapon = "RoyalFlush", Name = "ROYAL FLUSH", Icon = "crown", Id = 3747800840 }, -- (B, 2026-12-19) created on Roblox at 39 R$
		}
		for _, w in INSTANT_WEAPONS do
			local item: Item = {
				Key = RobuxShopConfig.MatchToolPrefix .. w.Weapon, Kind = "Product", Section = "MatchTool", Name = "INSTANT " .. w.Name,
				Text = "The " .. w.Name .. " now. THIS MATCH ONLY", Icon = w.Icon, Id = w.Id, Enabled = true,
				Grant = { MatchTool = w.Weapon },
			}
			table.insert(RobuxShopConfig.Items, item)
			RobuxShopConfig.ByKey[item.Key] = item
		end
		local bb, vip, sp, mt = RobuxShopConfig.ByKey.BigBag, RobuxShopConfig.ByKey.VIP, RobuxShopConfig.ByKey.StarterPack, RobuxShopConfig.ByKey.MaxTool
		if bb then
			bb.Text = "Every tool holds twice as much" -- was "Every bag holds twice as much"
		end
		if vip then
			vip.Text = "20% off gear, a free maxed skill branch, Lucky Die at max capacity" -- was "..., Lucky Die + Gym Duffel"
			if vip.Lines and vip.Lines[3] then
				vip.Lines[3] = "START WITH LUCKY DIE (MAX CAPACITY)" -- was "START WITH LUCKY DIE + GYM DUFFEL"
			end
		end
		if sp then
			sp.Text = "Auto Grab forever, 2x tokens 1 h, 100 gems, start with Lucky Die max capacity for 1 game" -- was "... Lucky Die + Gym Duffel ..."
			if sp.Lines and sp.Lines[4] then
				sp.Lines[4] = "START WITH: LUCKY DIE MAX CAPACITY FOR 1 GAME" -- was "START WITH: LUCKY DIE AND GYM DUFFEL FOR 1 GAME"
			end
		end
		if mt then
			mt.Text = "The JACKPOT GAUNTLET and no capacity limit for 60 seconds" -- was "... and no bag limit ..."
		end
		-- (B, 2026-12-18, RackV2) AUTO BURN and AUTO GRAB named the bag too (the game's texts only: the descriptions on
		-- Roblox change only on the user's OK)
		local autoSell, autoGrab = RobuxShopConfig.ByKey.AutoSell, RobuxShopConfig.ByKey.AutoGrab
		if autoSell then
			autoSell.Text = "A full load sells itself anywhere and burns at once" -- was "A full bag sells itself ..."
		end
		if autoGrab then
			autoGrab.Text = "Cash near you flies into your hands" -- was "... flies into your bag"
		end
	end
end

-- (Agent A, 2026-12-22, record A-2026-12-22-monetization; user: "Costruiscilo", 99 R$) FOREVER RAKE: every heist starts with
-- the BILL RAKE at max CAPACITY (Systems/ShopPerks, as the VIP's Lucky Die), only with Shared/OfferFlags.RakePass. HIGH
-- ROLLER gives it ("every game pass"), through Gives as the +1 CLASS SLOT: its "SAVE N%" does not count it. Art = the
-- UPGRADES window's picture of the rake. The pass was
-- created on Roblox on 2026-12-22 (99 R$, user: "Crealo") and is OFF SALE there until the version that gives it is live.
do
	local offers = require(script.Parent:WaitForChild("OfferFlags")) :: any
	if offers.RakePass then
		local item: Item = {
			Key = "RakePass", Kind = "Pass", Section = "Passes", Name = "FOREVER RAKE",
			Text = "Start every match with the Bill Rake at max capacity", Icon = "handTool", Color = "hudShop",
			Tag = "NEW!", Id = 2130643211, Enabled = true, Art = "rbxassetid://114921848726210",
		}
		table.insert(RobuxShopConfig.Items, item)
		RobuxShopConfig.ByKey[item.Key] = item
		local hr = RobuxShopConfig.ByKey.HighRoller :: any
		if hr then
			hr.Gives = hr.Gives or {}
			table.insert(hr.Gives, item.Key)
			if type(hr.Lines) == "table" and type(hr.Lines[2]) == "string" then
				hr.Lines[2] = (string.gsub(hr.Lines[2], "%+ (%d+) MORE", function(n: string)
					return "+ " .. (tonumber(n) :: number + 1) .. " MORE"
				end))
			end
		end
	end
end

-- (B, 2026-12-20, record B-2026-12-20-xmas-build; contracts B-2026-12-18-xmas-contracts Q9) CHRISTMAS CANE PACKS, only with
-- Shared/ReleaseFlags.Update1 (off: no rows, so a receipt for them stays NotProcessedYet). One developer product per
-- Shared/Christmas/XmasEconomy.Packs row (canes = its Canes; the Robux price lives on the Creator Dashboard, Robux here is
-- for display only). Section "CanePack" is not a section of the shop window (like MaxTool): A's crate window sells them
-- (RobuxShop "Buy", gated by Systems/XmasCrates.PackRefusal). Id 0 = not created on Roblox yet: never prompted, never
-- matched by a receipt. The Ids stay 0 in every publish before the Christmas one (the user creates them: U8).
do
	local flags = require(script.Parent:WaitForChild("ReleaseFlags")) :: any
	if flags.Update1 then
		local econ = require(script.Parent:WaitForChild("Christmas"):WaitForChild("XmasEconomy")) :: any
		local IDS: { [string]: number } = { CanePack1 = 0, CanePack2 = 0, CanePack3 = 0, CanePack4 = 0, CanePack5 = 0 }
		for _, p in (econ.Packs or {}) :: { any } do
			if type(p.Key) == "string" and type(p.Canes) == "number" and not RobuxShopConfig.ByKey[p.Key] then
				local item: Item = {
					Key = p.Key, Kind = "Product", Section = "CanePack", Name = string.format("%d CANDY CANES", p.Canes), Text = "",
					Icon = "star", Id = IDS[p.Key] or 0, Enabled = true, Grant = { Canes = p.Canes },
				}
				table.insert(RobuxShopConfig.Items, item)
				RobuxShopConfig.ByKey[item.Key] = item
			end
		end
	end
end

-- (A, 2026-11-24) a pass whose ownership is checked: created on Roblox, on sale or retired (OffSale)
function RobuxShopConfig.Owned(item: Item): boolean
	return item.Kind == "Pass" and item.Id > 0
end

return RobuxShopConfig
