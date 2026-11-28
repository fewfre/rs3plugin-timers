-- src/sound/list.lua — The alarm sounds offered in the editor, and the fallbacks.
--
-- Data only; src/sound/controller.lua looks the names up and plays them. Edit the lists here.

-- Display label -> sound. Every alarm is one of the game's own sounds: `name` is
-- its name, looked up in id.Sound when played, so a game update that renumbers
-- sounds can't make it play the wrong one; it is also the key stored with a timer. Names come from the game's sound name table (README,
-- "Game sound IDs"). Sound effects come first, then voice lines ("Voice: ...").
-- Labels say where a sound is from (minigame, skill) and voice lines who says
-- them, where that's known (for the Croesus lines the speaker isn't clear from
-- the name). No sound files are bundled: Jagex's guidelines put custom resources
-- such as sounds under extra review.
-- "" is None (silent). Stored timers keep the key, so reordering is safe. A key
-- that is no longer here, or whose name the game no longer knows, is missing:
-- the first of FALLBACK_SOUNDS the game has plays instead, and the editor says so.
local SOUNDS = {
	{ label = "None", key = "" },
	{ label = "Achievement", name = "CHEEVO_ACHIEVEMENT_COMPLETE_SOUND_V3" },
	{ label = "Church bell", name = "CHURCH_BELL" },
	{ label = "Carousel ding", name = "MTXFEST17_CAROUSEL_DINGNOCHEER_01" },
	{ label = "Gem challenge win", name = "MTX91_CHALLENGE_GEMS_WIN" },
	{ label = "Honk honk", name = "EASTER16_HONK_HONK" },
	{ label = "Discordant horn", name = "AZZ_QUEST_DISCORDANT_HORN_01" },
	{ label = "Clock chime", name = "OUT2_CLOCK_CHIME" },
	{ label = "Level up sparkle", name = "LEVEL_UP_SPARKLE" },
	{ label = "Champion scroll fanfare", name = "CHAMPIONS_SCROLL_FANFARE" },
	{ label = "Fanfare (clan theatre)", name = "CLAN_THEATRE_MUSIC_FANFARE" },
	{ label = "Thok escape fanfare", name = "DM_THOK_ESCAPE_FANFARE" },
	{ label = "Quest complete (Het)", name = "DAR_MU_HET_QUEST_COMPLETE_01" },
	{ label = "Wasp warning", name = "EASTER25_BEEKEEPING_WASP_WARNING_01" },
	{ label = "Air horn", name = "MTXBEACH_AIR_HORN" },
	{ label = "H.A.M. base alarm", name = "CHOSEN_HAM_BASE_ALARM" },
	{ label = "Heist alarm", name = "MAH3_HEIST_ALARM" },
	{ label = "Obnoxious Buzz", name = "MTXFAIR17_ZOLTAN_MACHINE_HORN_SOUND" },
	
	{ label = "Info popup (Archaeology)", name = "ARCH_INFO_POPUP" },
	{ label = "Research finished (Archaeology)", name = "ARCH_RESEARCH_FINISHED" },
	{ label = "Discovery (Invention)", name = "INVENT_DISCOVERY_SUCCESS" },
	{ label = "Whistle call (Agility)", name = "WHISTLE_CALL" },
	{ label = "Ritual complete (Necromancy)", name = "NECRO_SFX_RITUAL_COMPLETE_01" },
	{ label = "Skillcape fanfare (Crafting)", name = "SKILLCAPE_EMOTE_CRAFTING_FANFARE" },
	
	{ label = "Minigame alert", name = "DEVCOM_MINIGAME_ALERT" },
	{ label = "Horn (Dominion Tower)", name = "DOM_ARENA_BLOW_HORN" },
	{ label = "Whistle (Gnomeball)", name = "GNOME_IMP_GNOMEBALL_WHISTLE" },
	{ label = "Bugle call (Fishing contest)", name = "FISHCOMP_BUGLE_CALL_PLAYERS" },
	{ label = "Big fish bugle (Fishing contest)", name = "FISHCOMP_BUGLE_CAUGHT_BIG_FISH" },
	{ label = "Honk (Fishing contest)", name = "FISHCOMP_KLAXON" },
	{ label = "Challenge (Stealing Creation)", name = "SC_CHALLENGE_OR_ALLY" },
	{ label = "Time running out (Conquest)", name = "VK_CONQ_TIME_RUNNING_OUT_01" },
	{ label = "Time out (Conquest)", name = "VK_CONQ_TIME_OUT_01" },
	{ label = "Warning (Conquest)", name = "VK_CONQ_WARNING_01" },
	{ label = "Your turn (Conquest)", name = "VK_CONQ_YOUR_TURN_01" },
	
	{ label = "Rooster", name = "ROOSTER_1" },
	{ label = "Cat meow", name = "MAH5_CAT_MEOW" },
	{ label = "Dog bark", name = "DOG_BARK" },
	{ label = "Goat bleat", name = "ANIMAL_GOAT_SINGLE_BLEATSX1_NR_01" },
	{ label = "Horse whinny", name = "TRAIL17_HORSE_WHINNY_01" },
	{ label = "Parrot squawk", name = "PARROT_SQUAWK_1" },
	{ label = "Howl (Helwyr)", name = "PVM_HUB_TAUNT_HELWYR" },
	{ label = "Baby troll burp", name = "BABY_TROLL_EAT_BURP_1" },
	
	{ label = "Voice: Your timeline ends here (Kerapac)", name = "NOD_FRONT_KERAPAC_BOSS_VO_YOUR_TIMELINE_ENDS_HERE_01" },
	{ label = "Voice: Flame wielder it is time (TzKal-Zuk)", name = "EGWD_VO_FUL_ZUK_FLAMEWIELDER_IT_IS_TIME" },
	{ label = "Voice: Finally, after thousands (TzKal-Zuk)", name = "EGWD_VO_FUL_ZUK_FINALLY_AFTER_THOUSANDS" },
	{ label = "Voice: Now true battle begins (TzKal-Zuk)", name = "EGWD_VO_FUL_ZUK_NOW_THE_TRUE_BATTLE_ALT2" },
	{ label = "Voice: Pathetic (TzKal-Zuk)", name = "EGWD_VO_FUL_ZUK_PATHETIC" },
	{ label = "Voice: Pitiful (Kerapac)", name = "NOD_FRONT_KERAPAC_BOSS_VO_PITIFUL_01" },
	{ label = "Voice: Pitiful (Mina)", name = "HH2_VO_TAUNT_MINA_001" },
	{ label = "Voice: Pitiful (Vas)", name = "HH2_VO_TAUNT_VAS_001" },
	{ label = "Voice: Pathetic (Amascut)", name = "DQB_AMASCUT_VO_BARK_001" },
	{ label = "Voice: Pathetic (Rasial)", name = "NECRO_INCIDENTAL_VO_RASIAL_008_ALT1" },
	{ label = "Voice: Running out of time (Rasial)", name = "NECRO_INCIDENTAL_VO_RASIAL_015" },
	{ label = "Voice: Hurry up! (Rasial)", name = "NECRO_INCIDENTAL_VO_RASIAL_014_ALT8" },
	{ label = "Voice: Hurry, hurry (Blood Warden)", name = "COS_NPC_BLOOD_WARDEN_HURRY_HURRY" },
	{ label = "Voice: Cling to final moments (Zamorak)", name = "EGWD_ZAMBOSS_VO_ZAM_BESERKEND_02" },
	{ label = "Voice: Enough! This ends now (Nomad)", name = "NOMAD_THIS_ENDS_NOW" },
	{ label = "Voice: Face me (Nomad)", name = "NOMAD_FACE_ME" },
	{ label = "Voice: Game over, mortal (Crucible)", name = "CRUCIBLE_TAUNT_GAME_OVER" },
	{ label = "Voice: Unlucky nubcake (Crucible)", name = "CRUCIBLE_TAUNT_NUBCAKE" },
	{ label = "Voice: Muhahaha (Evil Chicken)", name = "EVIL_CHICKEN_MUHAHAHA" },
	{ label = "Voice: Time grows short (Croesus fight)", name = "EGWD_VO_BIK_CROESUS_SHOUTOUTS_TIME_GROWS_SHORT_PLEASE_HURRY" },
	{ label = "Voice: Now is the time (Croesus fight)", name = "EGWD_VO_BIK_CROESUS_SHOUTOUTS_NOW_IS_THE_TIME" },
	{ label = "Voice: There is no time (Croesus fight)", name = "EGWD_VO_BIK_CROESUS_SHOUTOUTS_THERE_IS_NO_TIME" },
	{ label = "Voice: Is going to wake (Croesus fight)", name = "EGWD_VO_BIK_CROESUS_SHOUTOUTS_IS_GOING_TO_WAKE" },
	{ label = "Voice: Rest will soon end (Croesus fight)", name = "EGWD_VO_BIK_CROESUS_SHOUTOUTS_THE_DAGANNOTH_S_REST_WILL_SOON_END_BE_READY_ALT1" },
	{ label = "Voice: It's over, run (Croesus fight)", name = "EGWD_VO_BIK_CROESUS_SHOUTOUTS_ITS_OVER_RUN_IF_YOU_VALUE" },
	-- The Mighty Zoltan's lines are numbered, not named; what each says was heard in the client.
	{ label = "Voice: Always a U in failure (Zoltan)", name = "MTXFAIR17_VO_ZOLTAN_MACHINE_25" },
	{ label = "Voice: Just because you're unique (Zoltan)", name = "MTXFAIR17_VO_ZOLTAN_MACHINE_21" },
	{ label = "Voice: Die alone, poorly dressed (Zoltan)", name = "MTXFAIR17_VO_ZOLTAN_MACHINE_14" },
	{ label = "Voice: Today youngest you will be (Zoltan)", name = "MTXFAIR17_VO_ZOLTAN_MACHINE_19" },
	{ label = "Voice: If at first you don't succeed (Zoltan)", name = "MTXFAIR17_VO_ZOLTAN_MACHINE_24" },
	{ label = "Voice: Cabbage! (Brassica Prime)", name = "INVENT_VO_PRIME_CABBAGE" },
	{ label = "Voice: Giant cabbage (Brassica Prime)", name = "INVENT_VO_PRIME_GIANT_CABBAGE" },
	{ label = "Voice: Cabbage in the sky (Brassica Prime)", name = "INVENT_VO_PRIME_CABBAGE_IN_THE_SKY" },
	{ label = "Voice: Space cabbages (Brassica Prime)", name = "INVENT_VO_PRIME_SPACE_CABBAGES" },
	{ label = "Voice: Moo (April Fools cow)", name = "APRIL15_COW_MOO_ALEX_01" },
	{ label = "Voice: Happy moo (April Fools cow)", name = "APRIL15_COW_MOO_HAPPY_JAMES_01" },
	-- Dev plugins only, and listed even though the game has no such sound: pick it
	-- and save to see what a missing alarm does (the editor's "Missing: ..." entry
	-- and note, and the fallback at finish).
	{ label = "Test: missing sound (dev only)", name = "PERSISTENT_TIMERS_TEST_NO_SUCH_SOUND", devTest = true },
}

-- What a timer plays when its own alarm can't be played: it was dropped from
-- this list or from the game (until another is picked). The first of these the
-- game still has, in case a game update removes one.
local FALLBACK_SOUNDS = {
	"CHEEVO_ACHIEVEMENT_COMPLETE_SOUND_V3", -- Achievement
	"ARCH_INFO_POPUP", -- Info popup
	"MTX91_CHALLENGE_GEMS_WIN", -- Gem challenge win
}

return {
	SOUNDS = SOUNDS,
	FALLBACK_SOUNDS = FALLBACK_SOUNDS,
}
