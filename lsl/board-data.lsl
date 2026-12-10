
// ============================================================================
// LUSKWOOD BOARD - DATA SCRIPT  v0.1
// Goes in the ROOT prim of the board linkset as a SECOND script next to
// "Board Code" (suggested script name: "Board Data").
//
// WHY THIS EXISTS: the engine script kept dying with Stack-Heap Collision
// because its 64 KB Mono budget had to hold the game logic AND the tables.
// Linkset data is region-side storage (128 KiB per linkset) that does NOT
// count against any script's memory. This script owns the tables and seeds
// them into linkset data at every boot; the engine reads rows on demand.
//
// KEYS WRITTEN (all idempotent, safe to reset anytime):
//   deed0 .. deed39   "Name|type|price|group"  one key per board space
//   chance            the Chance deck CSV, cards "text|effect" comma-joined
//   chest             the Community Chest deck CSV
//   coords            the 40-space capture blob, ONLY written when the key
//                     is empty, so a live calibration is NEVER clobbered
//
// Type codes match the engine: T_PROP 0, T_RAIL 1, T_UTIL 2, T_CHANCE 3,
// T_CHEST 4, T_TAX 5, T_GO 6, T_JAIL 7, T_GOTOJAIL 8, T_PARK 9.
// Group codes match the engine: G_NONE 0, G_GREEN 1, G_LBLUE 2, G_DBLUE 3,
// G_PINK 4, G_ORANGE 5, G_YELLOW 6, G_RED 7, G_BROWN 8.
//
// VERIFY flags still open on the board art (same as the engine had them):
// pink order 11/13/14, Electric Stabilizer name+price at 12, Linden Bell
// price at 15, Teleport Stones price+type at 25, tax amounts at 4 and 38.
// ============================================================================

seed() {
    // ---- deed table: 40 spaces in board order, GO first -------------------
    llLinksetDataWrite("deed0",  "GO|6|0|0");
    llLinksetDataWrite("deed1",  "Dance Drink or Die|0|60|8");
    llLinksetDataWrite("deed2",  "Community Chest|4|0|0");
    llLinksetDataWrite("deed3",  "Morris Sandbox|0|60|8");
    llLinksetDataWrite("deed4",  "Pay Land Tier|5|150|0");     // VERIFY amount
    llLinksetDataWrite("deed5",  "Milkyway Stargate|1|200|0");
    llLinksetDataWrite("deed6",  "Primtionary|0|100|2");
    llLinksetDataWrite("deed7",  "Chance|3|0|0");
    llLinksetDataWrite("deed8",  "Perry Playground|0|100|2");
    llLinksetDataWrite("deed9",  "Zendo Board|0|120|2");
    llLinksetDataWrite("deed10", "Just Visiting|7|0|0");
    llLinksetDataWrite("deed11", "Perry Arcade|0|160|4");      // VERIFY order 11/13/14
    llLinksetDataWrite("deed12", "Electric Stabilizer|2|200|0"); // VERIFY name+price
    llLinksetDataWrite("deed13", "Clara Public Cabins|0|140|4"); // VERIFY order 11/13/14
    llLinksetDataWrite("deed14", "Forgotten Shack|0|140|4");    // VERIFY order 11/13/14
    llLinksetDataWrite("deed15", "Linden Bell|1|150|0");       // VERIFY price
    llLinksetDataWrite("deed16", "Amphitheatre|0|180|5");
    llLinksetDataWrite("deed17", "Community Chest|4|0|0");
    llLinksetDataWrite("deed18", "Luskwood General Store|0|180|5");
    llLinksetDataWrite("deed19", "Eltee Head Pub|0|200|5");
    llLinksetDataWrite("deed20", "Free Camping|9|0|0");
    llLinksetDataWrite("deed21", "Trotsdale Square|0|220|7");
    llLinksetDataWrite("deed22", "Chance|3|0|0");
    llLinksetDataWrite("deed23", "Olive Cabin|0|220|7");
    llLinksetDataWrite("deed24", "H-Bomb Lounge|0|240|7");
    llLinksetDataWrite("deed25", "Teleport Stones|1|200|0");  // VERIFY price+type
    llLinksetDataWrite("deed26", "Lusk Estates|0|260|6");
    llLinksetDataWrite("deed27", "Squeegee Park|0|260|6");
    llLinksetDataWrite("deed28", "Lighthouse Service|2|150|0");
    llLinksetDataWrite("deed29", "Retro Skunk Cafe|0|280|6");
    llLinksetDataWrite("deed30", "Go To Cornfield|8|0|0");
    llLinksetDataWrite("deed31", "Tehama Sands|0|300|1");
    llLinksetDataWrite("deed32", "Freelon Wilds|0|300|1");
    llLinksetDataWrite("deed33", "Community Chest|4|0|0");
    llLinksetDataWrite("deed34", "Tehama Estates|0|320|1");
    llLinksetDataWrite("deed35", "Aerodrome|1|200|0");
    llLinksetDataWrite("deed36", "Chance|3|0|0");
    llLinksetDataWrite("deed37", "The Old Lab|0|350|3");
    llLinksetDataWrite("deed38", "Pay Resident|5|150|0");     // VERIFY amount
    llLinksetDataWrite("deed39", "Tree Platform|0|400|3");

    // ---- Chance deck: text|effect, comma between cards ---------------------
    string chance = "Pay your tier early. Pay L$150|pay150,";
    chance += "You found a lucky prim. Collect L$50|get50,";
    chance += "Teleport error: proceed to Just Visiting|goto20,";
    chance += "Region restart rolled you back 3 spaces|back3,";
    chance += "The Cornfield guards arrest you. Go directly|jail,";
    chance += "Catch the next pod: nearest station|nextrail,";
    chance += "Your item sold on the marketplace. Collect L$100|get100,";
    chance += "Sim rollback refund. Collect L$20|get20,";
    chance += "Premium account bonus. Collect L$150|get150,";
    chance += "Griefing fine. Pay L$50|pay50";
    llLinksetDataWrite("chance", chance);

    // ---- Community Chest deck ----------------------------------------------
    string chest = "Group gift split. Collect L$50|get50,";
    chest += "Tier refund. Collect L$100|get100,";
    chest += "Pay the region cleanup fee. Pay L$100|pay100,";
    chest += "You won a photo contest. Collect L$120|get120,";
    chest += "Deadhead teleports cost you. Pay L$50|pay50,";
    chest += "Linden Bell dividend. Collect L$25|get25,";
    chest += "Your rental box paid out. Collect L$75|get75,";
    chest += "You mowed the community field. Collect L$30|get30";
    llLinksetDataWrite("chest", chest);

    // ---- coordinate fallback: only when never calibrated -------------------
    // The 2026-12-10 probe capture (board 0.6x0.6) scaled by 5/3 for the
    // 1x1x0.01 resize. A live calibration in "coords" always wins; this
    // blob is only written when the key is empty.
    if (llLinksetDataRead("coords") == "") {
        string c = "<0.41010,-0.40795,0.00500>;";
        c += "<0.30917,-0.42068,0.00500>;";
        c += "<0.23262,-0.41970,0.00500>;";
        c += "<0.15457,-0.42383,0.00500>;";
        c += "<0.07660,-0.41357,0.00500>;";
        c += "<-0.00158,-0.41685,0.00500>;";
        c += "<-0.07722,-0.41918,0.00500>;";
        c += "<-0.15488,-0.41738,0.00500>;";
        c += "<-0.23488,-0.41905,0.00500>;";
        c += "<-0.30480,-0.41862,0.00500>;";
        c += "<-0.40028,-0.40135,0.00500>;";
        c += "<-0.40743,-0.30815,0.00500>;";
        c += "<-0.40970,-0.23107,0.00500>;";
        c += "<-0.41812,-0.15353,0.00500>;";
        c += "<-0.42015,-0.07848,0.00500>;";
        c += "<-0.41802,0.00010,0.00500>;";
        c += "<-0.41767,0.07937,0.00500>;";
        c += "<-0.41405,0.15317,0.00500>;";
        c += "<-0.42005,0.23035,0.00500>;";
        c += "<-0.41982,0.30810,0.00500>;";
        c += "<-0.41018,0.40833,0.00500>;";
        c += "<-0.31283,0.41165,0.00500>;";
        c += "<-0.23425,0.41482,0.00500>;";
        c += "<-0.15368,0.42018,0.00500>;";
        c += "<-0.08075,0.42058,0.00500>;";
        c += "<0.00067,0.42038,0.00500>;";
        c += "<0.07558,0.42265,0.00500>;";
        c += "<0.15402,0.42262,0.00500>;";
        c += "<0.23328,0.41895,0.00500>;";
        c += "<0.31295,0.42063,0.00500>;";
        c += "<0.40927,0.40830,0.00500>;";
        c += "<0.42127,0.31162,0.00500>;";
        c += "<0.42033,0.23463,0.00500>;";
        c += "<0.41598,0.15600,0.00500>;";
        c += "<0.42035,0.07995,0.00500>;";
        c += "<0.41623,-0.00325,0.00500>;";
        c += "<0.41815,-0.07775,0.00500>;";
        c += "<0.42243,-0.15437,0.00500>;";
        c += "<0.41822,-0.23160,0.00500>;";
        c += "<0.42145,-0.30545,0.00500>";
        llLinksetDataWrite("coords", c);
        llOwnerSay("Board Data: seeded 40 spaces, 2 decks and the " +
                   "coordinate fallback.");
        return;
    }
    llOwnerSay("Board Data: seeded 40 spaces and 2 decks; existing " +
               "calibration kept.");
}

default {
    state_entry() { seed(); }
    on_rez(integer p) { llResetScript(); }
    // reseed on every boot: after a wipe, reset this script (or re-rez the
    // board) and the tables come back. The owner Reset command in the
    // engine deletes only the game keys, never these table keys.
}
