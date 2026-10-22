# styx craft orders

Craft orders between styx users, built into `styx_professions` (two new tabs: **Orders** and **New Order**, a popup,
and a mailbox helper). No new addon folder, so no new symlinks or release changes.

## Flow

1. **Request:** New Order tab → search a recipe (list = recipes your guild shares through styx professions) or drop
   an item / shift-click an item link → quantity, **I provide the materials**, **Tip (gold)** → Post order.
   The Recipes tab also has an **Order** button.
2. **Notify:** the order goes out as an addon message to the guild and your group. Every styx user decides locally:
   knows the recipe → popup (Accept / Decline) + chat line + sound. Has the profession but never opened its window
   → popup with "check your recipes". Otherwise → only listed in the Orders tab.
3. **Answer:** the crafter clicks Accept/Decline (popup or Orders tab). The requester's client decides (first accept
   wins) and broadcasts the new state, so everyone sees "Accepted by X".
4. **Mail:** at a mailbox → Send Mail tab → styx panel at its bottom right (NaowhForever's Alts/Attach buttons sit top
   right) → **Fill mail** sets To + Subject and attaches from the bags. The player clicks Blizzard's **Send**.
   - Requester: the materials, to the crafter. Orders nobody accepted yet show greyed out ("waiting for a crafter").
   - Crafter: what you crafted (`qty` x the recipe's `quantityMin`), to the requester. Greyed out ("craft it first")
     while none of it is in your bags.
5. **Craft:** once the crafter's bags hold the materials for everything still missing, a popup offers **Craft**
   (once per session, also on the "X confirmed: you craft Y" popup). The Orders tab shows **Craft xN** instead of
   Done while you can craft. Crafting only works with the profession open: the first click opens it at the recipe,
   then the popup comes back (it also pops up whenever you open that profession) and the next click crafts.
6. **Finish:** styx confirms by itself (see below). Manual fallback: crafter presses **Done** (or Decline to give
   it back), requester presses **Received**. Requester can cancel any time.
7. **History:** the Orders tab's **History** filter lists every order you posted or crafted (90 days) with a timeline:
   posted, accepted by, materials sent to, gave it back, sent to, done, received, cancelled, expired.

## Auto-confirm (mail and trades)

A mail you send (filled by styx or written yourself) and a finished trade count when they go to the other side of an
order:

| who | hands over | result |
| --- | --- | --- |
| requester | a material of the order, to its crafter | materials sent (`ms`), recipe untracked |
| crafter | the crafted item, to the requester | delivered: `done` whispered; requester offline → sent when their `ord.list` / `ord.put` arrives |
| requester | gets the crafted item from the crafter (inbox or trade) | received, order done |

- **Mail:** a `SendMail` post-hook reads the attachments, `MAIL_SEND_SUCCESS` applies them. A mail filled by the
  panel counts for that order only (and without matching items when styx doesn't know them).
- **Trades:** the trade window's items (`GetTradePlayerItemInfo` / `GetTradeTargetItemInfo`) and the partner
  (`NameUtil.GetUnmodifiedUnitFullName("NPC")`) are read while it's open; `UI_INFO_MESSAGE` with
  `ERR_TRADE_COMPLETE` says it went through. Cancelled trades change nothing. Gold isn't tracked.

## Objective tracker

Blizzard's recipe tracking (the **Profession** section of the objective tracker: recipe name, then `have/need` per
material) works for recipes you can't craft. `C_TradeSkillUI.SetRecipeTracked(recipeID, true, false)` takes any recipe,
the same way Blizzard's crafting order form tracks recipes for customers.

- **Recipes tab:** **Track recipe** in the detail footer, for any recipe with materials. You untrack it (styx never does).
- **New Order:** with "I provide the materials" ticked, **Track materials** (on by default, remembered) tracks the recipe
  when you post.
- **Orders tab:** **Track materials** under MATERIALS while you still have to bring them: your order before the materials
  are sent, or an order you craft with your own materials.
- **Auto-untrack:** recipes styx tracked for orders (`styx_professionsDB.tracked[character]`) are untracked once none of
  your orders needs those materials from you (sent, cancelled, expired, done). A recipe you tracked before posting
  stays yours and stays tracked. Untracking it anywhere (Blizzard's tracker, NaowhForever's window) drops styx's claim.
- **One craft:** Blizzard's tracker shows the materials for one craft. For `x3` orders the styx MATERIALS list has
  the full amounts.
- **Combat:** styx never changes tracking in combat; changes wait for `PLAYER_REGEN_ENABLED` (the checkbox already
  shows them). The tracker handles `TRACKED_RECIPE_UPDATE` synchronously inside the addon's call, so it runs tainted,
  exactly like NaowhForever's Track Recipe checkbox. Keeping it out of combat avoids blocked actions there.

## Data model

`styx_professionsDB.orders[from .. "#" .. id]` (account-wide SavedVariables, like the profession cache):

| field | meaning |
| --- | --- |
| `id` | `GetServerTime() * 100 + n`, unique per requester |
| `from` | requester, `styx.PlayerName()` ("First Surname") |
| `recipe`, `prof` | recipe spellID, profession skill line (from the shared professions data) |
| `item` | crafted itemID (`C_TradeSkillUI.GetRecipeSchematic(...).outputItemID`) |
| `qty` | number of crafts, 1–20 |
| `mats` | "I provide the materials" |
| `tip` | copper (typed as gold, `COPPER_PER_GOLD`) |
| `status` | `open` → `accepted` → `done`, or `cancelled` / `expired` (7 days after creation) |
| `crafter` | who accepted |
| `rev` | bumped by the requester on every change; receivers drop older revisions |
| `created`, `updated` | server time |
| `matsSent` | requester mailed or traded the materials |
| `reagents` | `{ itemID, count, ... }` per craft, basic reagents from the schematic |
| `declined` | `{ [name] = true }`, local only (requester: who declined, crafter: you declined) |
| `pending` | local only: you accepted / pressed Done, waiting for the requester (30 s) |
| `received` | local only: when you got the crafted item (Received button, seen in your inbox or a trade) |
| `delivered` | local only, crafter: when you mailed or traded the crafted item to the requester |
| `log` | local only: timeline `{ t, e, who }`, max 20 entries; each client logs what it saw |

**The requester's copy is the truth.** Nobody can change someone else's order; crafters only send requests.
Max 10 active orders per character.

## History and owed materials

- **Kept:** active orders; orders you posted or crafted for 90 days; everyone else's closed orders for 3 days.
- **Mats owed:** you mailed materials to a crafter, and they gave the order back, let it expire or you cancelled,
  and they never pressed Done and you never got the item. Shows red in All/Your orders and History, with the date
  you mailed them and a Whisper button. Never pruned until you press **Received** or **Remove**.
- **Done** (yellow on your side): the crafter says it's sent but you haven't confirmed; it turns into **Received**
  when the item shows up in your inbox or you press Received.
- History is personal: each client keeps its own timeline, nothing about it goes over the network.

## Protocol

Prefix `STYX` through `styx.Comm` (AceSerializer + LibDeflate + AceComm). Short keys keep single orders in one message.

| kind | from → to | channel | payload | size |
| --- | --- | --- | --- | --- |
| `ord.put` | requester → everyone | GUILD + PARTY/RAID/INSTANCE_CHAT | one order: `id r p i q m t s c v at ms rg` | 81–143 B |
| `ord.list` | anyone → everyone | GUILD + group at login / group join (BULK) | `{ o = { order, ... } }`: all your orders, replaces the receiver's copy | 31 B empty, 279 B for 10 |
| `ord.list` reply | anyone with orders → asker | WHISPER, `reply = true` | same, throttled 30 s per player | |
| `ord.act` | crafter → requester | WHISPER | `{ id, a = accept / decline / done, rg }`; `done` also goes out by itself after delivering | 57–76 B |

- **255-byte limit:** every `ord.put`/`ord.act` fits one addon message. Only big `ord.list` snapshots go multi-part;
  AceComm splits and joins them, ChatThrottleLib paces them. Snapshots are capped at 30 orders (554 B).
- **No guild chat permission** (rank without "Guild Chat Speak"): broadcasts are whispered to online styx users.
- **Offline players** are never whispered (that prints "No player named ..."): Accept/Done are disabled while the
  requester is offline.
- **Validation:** every received order is rebuilt from known fields only (integer ranges, known statuses, plain
  names without `|` or control chars, reagent pairs, no timestamps in the future). Senders must be in the guild
  roster or your group.

## Lifecycle on the requester's client

| incoming | when | result |
| --- | --- | --- |
| accept | order open | accepted by sender, broadcast, popup "X accepted" |
| accept | already taken / closed | current state whispered back ("Y took it first" on their side) |
| decline | sender is the crafter | back to open, broadcast, popup "X gave it back" |
| decline | order open | noted under "Declined by", chat line |
| done | sender is the crafter | done, broadcast, popup "X finished" |

## Blizzard restrictions

| want | allowed? | what styx does |
| --- | --- | --- |
| Send the mail automatically | No. `SendMail` is restricted (protected for macros/scripts since 9.1.5); sending stays a player click | Fills the mail, the player clicks Send. A `SendMail` post-hook + `MAIL_SEND_SUCCESS` only *observe* it |
| Put the tip into the mail money / C.O.D. | Possible, but Forever routes mail money through Blizzard's secure transfer confirmation | Never touches money. The tip is part of the order; pay it however you agree (or the crafter uses C.O.D.) |
| Attach items | Yes: `C_Container.PickupContainerItem` / `SplitContainerItem` + `ClickSendMailItemButton` have no restriction flags in Forever's API docs | Attaches from a button click, splits partial stacks, skips soulbound and locked items, respects `ATTACHMENTS_MAX_SEND`. If the client refuses a split, the panel says "Attach yourself: ..." |
| Switch the mailbox to the Send tab | Only by running Blizzard's mail Lua from addon code (taints the Send click) | The panel sits on the Send Mail tab and appears when you open it |
| Blizzard crafting orders | `C_CraftingOrders` exists in the client, but Forever's profession window has no orders tab | Own system over addon messages |
| Read other players' recipes | No API | Uses the styx professions sync; your own list needs each profession window opened once |
| Know the crafter sent the item | Yes: inbox headers and attachments are readable (`GetInboxHeaderInfo`, `GetInboxItem`) | `MAIL_INBOX_UPDATE`: an inbox mail from the crafter with the ordered item marks it received |
| Know a trade happened | Yes: trade slots are readable, `UI_INFO_MESSAGE` reports `ERR_TRADE_COMPLETE`. Only the trade money functions (`C_TradeInfo.SetTradeMoney` etc.) have `HasRestrictions` | Reads items only, never touches trade money |
| Craft from an addon button | Yes: `C_TradeSkillUI.CraftRecipe` and `OpenRecipe` have no restriction flags, but crafting needs the profession open | Craft opens the profession at the recipe first; the next click crafts (`numCasts` = crafts still missing). Each craft starts from a click |
| Track a recipe you can't craft | Yes: `C_TradeSkillUI.SetRecipeTracked` / `IsRecipeTracked` have no restriction flags, only `SecretArguments = AllowedWhenUntainted` (plain numbers are fine). The tracker's update then runs tainted | Track recipe / Track materials checkboxes; changes wait for the end of combat. If the game refuses, styx says so |
| Shift-click links into an addon box | Blizzard's `ChatFrameUtil.InsertLink` only fills chat and its own boxes | `hooksecurefunc` post-hook fills the New Order search box while it has focus |
| Popups in combat | Allowed, but distracting | Popups wait for `PLAYER_REGEN_ENABLED`, the chat line comes right away |

## Files

- `styx_professions/Orders.lua`: data, protocol, matching, notifications
- `styx_professions/Mail.lua`: mailbox panel and attaching
- `styx_professions/Track.lua`: objective tracker (track, auto-untrack, combat queue)
- `styx_professions/Craft.lua`: Craft button (ready check, popups, open profession / craft)
- `styx_professions/Trade.lua`: finished trades confirm orders
- `styx_professions/UI/Orders.lua`, `UI/NewOrder.lua`, `UI/Toast.lua`: Orders tab, New Order tab, popup
- `styx/UI/Widgets.lua`: `UI.Checkbox`
- `styx/tools/test/test_orders.lua`: fake-client test of the whole flow

Frames are built in Lua with the styx widgets, like the rest of the suite (no XML).
