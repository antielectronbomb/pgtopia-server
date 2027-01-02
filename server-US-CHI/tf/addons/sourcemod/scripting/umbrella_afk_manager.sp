#include <sourcemod>
#include <sdktools>
#include <multicolors>

#pragma semicolon 1
#pragma newdecls required

#define PLUGIN_VERSION "1.1.1"
#define TEAM_NONE 0
#define DEFAULT_SPECTATOR_TEAM 1
#define TF_DEATHFLAG_DEADRINGER (1 << 5)

// Modos de observador comunes a todos los juegos Source (valores 1-4 iguales
// en CS:S, CS:GO, TF2, L4D, DoD:S y HL2:DM).
#define UAFK_OBS_MODE_DEATHCAM 1
#define UAFK_OBS_MODE_FREEZECAM 2
#define UAFK_OBS_MODE_IN_EYE 4

enum AdminImmunityMode
{
	AdminImmunity_None = 0,
	AdminImmunity_All = 1,
	AdminImmunity_KickOnly = 2,
	AdminImmunity_MoveOnly = 3
};

enum AfkAction
{
	AfkAction_Move = 0,
	AfkAction_Kick = 1
};

public Plugin myinfo =
{
	name = "Umbrella AFK Manager",
	author = "Ayrton09",
	description = "Camera-only AFK manager",
	version = PLUGIN_VERSION,
	url = "https://github.com/Ayrton09/umbrella-afk-manager"
};

ConVar g_CvarVersion;
ConVar g_CvarEnabled;
ConVar g_CvarIgnoreBots;
ConVar g_CvarExcludeDead;
ConVar g_CvarSpectatorTeam;
ConVar g_CvarMoveEnabled;
ConVar g_CvarMoveTime;
ConVar g_CvarMoveWarnTime;
ConVar g_CvarMoveMinPlayers;
ConVar g_CvarMoveAnnounce;
ConVar g_CvarKickMode;
ConVar g_CvarKickTime;
ConVar g_CvarKickWarnTime;
ConVar g_CvarKickMinPlayers;
ConVar g_CvarKickAnnounce;
ConVar g_CvarSpawnTime;
ConVar g_CvarSpawnWarnTime;
ConVar g_CvarWarnInterval;
ConVar g_CvarAdminImmunity;
ConVar g_CvarAdminFlags;

bool g_Enabled;
bool g_IgnoreBots;
bool g_ExcludeDead;
bool g_MoveEnabled;
bool g_ShouldRunChecks;
bool g_InvalidSpectatorTeamLogged;
bool g_ClientHuman[MAXPLAYERS + 1];
bool g_ClientTrackable[MAXPLAYERS + 1];
bool g_SpawnTracked[MAXPLAYERS + 1];
bool g_MovedByAfk[MAXPLAYERS + 1];
bool g_PendingKick[MAXPLAYERS + 1];
bool g_WasAlive[MAXPLAYERS + 1];
bool g_HasEyeAngles[MAXPLAYERS + 1];
bool g_HasSpawnEyeAngles[MAXPLAYERS + 1];
bool g_MoveWasEligible[MAXPLAYERS + 1];
bool g_KickWasEligible[MAXPLAYERS + 1];
bool g_SpawnMoveWasEligible[MAXPLAYERS + 1];
bool g_MoveFailLogged[MAXPLAYERS + 1];

EngineVersion g_Engine;
ConVar g_CvarTF2ArenaMode;

int g_KickMode;
int g_SpectatorTeam;
int g_HumanCount;
int g_LastTeam[MAXPLAYERS + 1];
int g_MoveMinPlayers;
int g_KickMinPlayers;
int g_MoveAnnounce;
int g_KickAnnounce;
int g_AdminFlags;
AdminImmunityMode g_AdminImmunityMode;

float g_MoveTime;
float g_MoveWarnTime;
float g_KickTime;
float g_KickWarnTime;
float g_SpawnTime;
float g_SpawnWarnTime;
float g_WarnInterval;
float g_LastActivity[MAXPLAYERS + 1];
float g_MoveEligibleSince[MAXPLAYERS + 1];
float g_KickEligibleSince[MAXPLAYERS + 1];
float g_SpawnStartedAt[MAXPLAYERS + 1];
float g_NextMoveWarn[MAXPLAYERS + 1];
float g_NextKickWarn[MAXPLAYERS + 1];
float g_NextSpawnWarn[MAXPLAYERS + 1];
float g_LastEyeAngles[MAXPLAYERS + 1][3];
float g_SpawnEyeAngles[MAXPLAYERS + 1][3];

public void OnPluginStart()
{
	LoadTranslations("umbrella_afk_manager.phrases");
	CInitColors();

	g_Engine = GetEngineVersion();
	if (g_Engine == Engine_TF2)
	{
		g_CvarTF2ArenaMode = FindConVar("tf_gamemode_arena");
	}

	g_CvarVersion = CreateConVar("sm_uafk_version", PLUGIN_VERSION, "Umbrella AFK Manager version.", FCVAR_NOTIFY | FCVAR_DONTRECORD);
	g_CvarEnabled = CreateConVar("sm_uafk_enabled", "1", "Enable the AFK manager. 0 = off, 1 = on.", FCVAR_NONE, true, 0.0, true, 1.0);
	g_CvarIgnoreBots = CreateConVar("sm_uafk_ignore_bots", "1", "Ignore bots. SourceTV and replay clients are always ignored. 0 = no, 1 = yes.", FCVAR_NONE, true, 0.0, true, 1.0);
	g_CvarExcludeDead = CreateConVar("sm_uafk_exclude_dead", "1", "Exclude dead players on playable teams. Spectators are still checked when the kick mode applies.", FCVAR_NONE, true, 0.0, true, 1.0);
	g_CvarSpectatorTeam = CreateConVar("sm_uafk_spectator_team", "1", "Spectator team number. Most Source games use 1.", FCVAR_NONE, true, 1.0);
	g_CvarMoveEnabled = CreateConVar("sm_uafk_move_enabled", "1", "Move AFK players to spectator. 0 = off, 1 = on.", FCVAR_NONE, true, 0.0, true, 1.0);
	g_CvarMoveTime = CreateConVar("sm_uafk_move_time", "60.0", "AFK seconds before moving a player to spectator. 0 = disabled.", FCVAR_NONE, true, 0.0);
	g_CvarMoveWarnTime = CreateConVar("sm_uafk_move_warn_time", "30.0", "Remaining seconds from which move warnings start.", FCVAR_NONE, true, 0.0);
	g_CvarMoveMinPlayers = CreateConVar("sm_uafk_move_min_players", "4", "Minimum human players required to move AFK players. 0 = no minimum.", FCVAR_NONE, true, 0.0);
	g_CvarMoveAnnounce = CreateConVar("sm_uafk_move_announce", "1", "Move announcement mode. 0 = off, 1 = all, 2 = admins.", FCVAR_NONE, true, 0.0, true, 2.0);
	g_CvarKickMode = CreateConVar("sm_uafk_kick_mode", "0", "AFK kick mode. 0 = off, 1 = all, 2 = except spectators, 3 = spectators only.", FCVAR_NONE, true, 0.0, true, 3.0);
	g_CvarKickTime = CreateConVar("sm_uafk_kick_time", "120.0", "AFK seconds before kicking a player. 0 = disabled.", FCVAR_NONE, true, 0.0);
	g_CvarKickWarnTime = CreateConVar("sm_uafk_kick_warn_time", "30.0", "Remaining seconds from which kick warnings start.", FCVAR_NONE, true, 0.0);
	g_CvarKickMinPlayers = CreateConVar("sm_uafk_kick_min_players", "6", "Minimum human players required to kick AFK players. 0 = no minimum.", FCVAR_NONE, true, 0.0);
	g_CvarKickAnnounce = CreateConVar("sm_uafk_kick_announce", "1", "Kick announcement mode. 0 = off, 1 = all, 2 = admins.", FCVAR_NONE, true, 0.0, true, 2.0);
	g_CvarSpawnTime = CreateConVar("sm_uafk_spawn_time", "15.0", "Seconds in spawn before moving a player to spectator. 0 = disabled.", FCVAR_NONE, true, 0.0);
	g_CvarSpawnWarnTime = CreateConVar("sm_uafk_spawn_warn_time", "10.0", "Remaining seconds from which spawn AFK warnings start.", FCVAR_NONE, true, 0.0);
	g_CvarWarnInterval = CreateConVar("sm_uafk_warning_interval", "5.0", "Minimum interval between warnings for the same player.", FCVAR_NONE, true, 1.0);
	g_CvarAdminImmunity = CreateConVar("sm_uafk_admin_immunity", "0", "Admin immunity. 0 = off, 1 = move+kick, 2 = kick only, 3 = move only.", FCVAR_NONE, true, 0.0, true, 3.0);
	g_CvarAdminFlags = CreateConVar("sm_uafk_admin_flags", "", "Immune admin flags. Empty = any admin; root is always immune when immunity is enabled.");

	HookManagedConVars();
	AutoExecConfig(true, "umbrella_afk_manager");
	RefreshSettings();

	HookEventEx("player_spawn", Event_PlayerSpawn, EventHookMode_Post);
	HookEventEx("player_team", Event_PlayerTeam, EventHookMode_Post);
	HookEventEx("player_death", Event_PlayerDeath, EventHookMode_Post);

	float now = Now();
	for (int client = 1; client <= MaxClients; client++)
	{
		ResetClientState(client, now);
	}

	// Sin TIMER_FLAG_NO_MAPCHANGE: OnPluginStart solo corre una vez, asi que el
	// timer debe sobrevivir a los cambios de mapa. El callback revalida cada
	// cliente con IsClientInGame, por lo que es seguro que persista.
	CreateTimer(1.0, Timer_CheckAfk, _, TIMER_REPEAT);
}

public void OnConfigsExecuted()
{
	RefreshSettings();
}

public void OnMapStart()
{
	float now = Now();
	for (int client = 1; client <= MaxClients; client++)
	{
		ResetClientState(client, now);
	}

	RefreshClientCacheAll();
}

public void OnClientPutInServer(int client)
{
	ResetClientState(client, Now());
	RefreshClientCache(client);
}

public void OnClientDisconnect(int client)
{
	if (g_ClientHuman[client])
	{
		g_HumanCount--;
	}

	g_ClientHuman[client] = false;
	g_ClientTrackable[client] = false;
	ResetClientState(client, 0.0);
}

public Action Timer_CheckAfk(Handle timer)
{
	if (!g_ShouldRunChecks)
	{
		return Plugin_Continue;
	}

	float now = Now();

	for (int client = 1; client <= MaxClients; client++)
	{
		CheckClientAfk(client, now, g_HumanCount);
	}

	return Plugin_Continue;
}

public void Event_PlayerSpawn(Event event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(event.GetInt("userid"));
	RefreshClientCache(client);
	if (!IsTrackableClient(client))
	{
		return;
	}

	float now = Now();
	g_MovedByAfk[client] = false;
	g_PendingKick[client] = false;
	StartClientAfkWindow(client, now, true);
}

public void Event_PlayerTeam(Event event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(event.GetInt("userid"));
	RefreshClientCache(client);
	if (!IsTrackableClient(client))
	{
		return;
	}

	int team = event.GetInt("team");
	HandleClientTeamStateChanged(client, team, Now());
}

public void Event_PlayerDeath(Event event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(event.GetInt("userid"));
	if (client <= 0 || client > MaxClients)
	{
		return;
	}

	// Muerte fingida (Dead Ringer del Spy en TF2): ignorarla evita cortar el
	// spawn-tracking de un jugador que sigue vivo. Se usa death_flags y no
	// IsPlayerAlive: el motor cambia m_lifeState despues de disparar
	// player_death, asi que durante el evento toda victima sigue "viva".
	if (g_Engine == Engine_TF2 && (event.GetInt("death_flags") & TF_DEATHFLAG_DEADRINGER) != 0)
	{
		return;
	}

	g_SpawnTracked[client] = false;
	g_SpawnStartedAt[client] = 0.0;
	g_HasSpawnEyeAngles[client] = false;
	g_WasAlive[client] = false;
}

public void OnManagedConVarChanged(ConVar convar, const char[] oldValue, const char[] newValue)
{
	RefreshSettings();
}

void HookManagedConVars()
{
	g_CvarEnabled.AddChangeHook(OnManagedConVarChanged);
	g_CvarIgnoreBots.AddChangeHook(OnManagedConVarChanged);
	g_CvarExcludeDead.AddChangeHook(OnManagedConVarChanged);
	g_CvarSpectatorTeam.AddChangeHook(OnManagedConVarChanged);
	g_CvarMoveEnabled.AddChangeHook(OnManagedConVarChanged);
	g_CvarMoveTime.AddChangeHook(OnManagedConVarChanged);
	g_CvarMoveWarnTime.AddChangeHook(OnManagedConVarChanged);
	g_CvarMoveMinPlayers.AddChangeHook(OnManagedConVarChanged);
	g_CvarMoveAnnounce.AddChangeHook(OnManagedConVarChanged);
	g_CvarKickMode.AddChangeHook(OnManagedConVarChanged);
	g_CvarKickTime.AddChangeHook(OnManagedConVarChanged);
	g_CvarKickWarnTime.AddChangeHook(OnManagedConVarChanged);
	g_CvarKickMinPlayers.AddChangeHook(OnManagedConVarChanged);
	g_CvarKickAnnounce.AddChangeHook(OnManagedConVarChanged);
	g_CvarSpawnTime.AddChangeHook(OnManagedConVarChanged);
	g_CvarSpawnWarnTime.AddChangeHook(OnManagedConVarChanged);
	g_CvarWarnInterval.AddChangeHook(OnManagedConVarChanged);
	g_CvarAdminImmunity.AddChangeHook(OnManagedConVarChanged);
	g_CvarAdminFlags.AddChangeHook(OnManagedConVarChanged);
}

void RefreshSettings()
{
	g_CvarVersion.SetString(PLUGIN_VERSION);

	g_Enabled = g_CvarEnabled.BoolValue;
	g_IgnoreBots = g_CvarIgnoreBots.BoolValue;
	g_ExcludeDead = g_CvarExcludeDead.BoolValue;
	g_SpectatorTeam = g_CvarSpectatorTeam.IntValue;
	if (g_SpectatorTeam <= TEAM_NONE)
	{
		g_SpectatorTeam = DEFAULT_SPECTATOR_TEAM;
		g_CvarSpectatorTeam.SetInt(DEFAULT_SPECTATOR_TEAM);
	}
	g_InvalidSpectatorTeamLogged = false;

	g_MoveEnabled = g_CvarMoveEnabled.BoolValue;
	g_MoveTime = g_CvarMoveTime.FloatValue;
	g_MoveWarnTime = g_CvarMoveWarnTime.FloatValue;
	g_MoveMinPlayers = g_CvarMoveMinPlayers.IntValue;
	g_MoveAnnounce = g_CvarMoveAnnounce.IntValue;
	g_KickMode = g_CvarKickMode.IntValue;
	g_KickTime = g_CvarKickTime.FloatValue;
	g_KickWarnTime = g_CvarKickWarnTime.FloatValue;
	g_KickMinPlayers = g_CvarKickMinPlayers.IntValue;
	g_KickAnnounce = g_CvarKickAnnounce.IntValue;
	g_SpawnTime = g_CvarSpawnTime.FloatValue;
	g_SpawnWarnTime = g_CvarSpawnWarnTime.FloatValue;
	g_WarnInterval = g_CvarWarnInterval.FloatValue;
	g_AdminImmunityMode = view_as<AdminImmunityMode>(g_CvarAdminImmunity.IntValue);

	bool wasRunningChecks = g_ShouldRunChecks;
	g_ShouldRunChecks = g_Enabled && ((g_MoveEnabled && (g_MoveTime > 0.0 || g_SpawnTime > 0.0)) || (g_KickMode > 0 && g_KickTime > 0.0));

	char flags[32];
	g_CvarAdminFlags.GetString(flags, sizeof(flags));
	g_AdminFlags = ReadFlagString(flags);
	RefreshClientCacheAll();

	// Mientras los chequeos estan apagados el idle sigue acumulandose. Al
	// reactivarlos se re-ancla la actividad de todos para que nadie sea
	// kickeado/movido en el primer tick sin haber recibido avisos.
	if (g_ShouldRunChecks && !wasRunningChecks)
	{
		ReanchorAllClients();
	}
}

void CheckClientAfk(int client, float now, int humanCount)
{
	if (!IsTrackableClient(client) || !IsClientInGame(client) || g_PendingKick[client] || IsClientInKickQueue(client))
	{
		// Cliente no chequeable: limpiar los flags de elegibilidad para que al
		// volver a serlo (p. ej. doble flip de ignore_bots) cuente como
		// transicion en vez de actuar con el idle acumulado.
		g_MoveWasEligible[client] = false;
		g_KickWasEligible[client] = false;
		g_SpawnMoveWasEligible[client] = false;
		return;
	}

	int team = GetClientTeam(client);
	if (team != g_LastTeam[client])
	{
		HandleClientTeamStateChanged(client, team, now);
		return;
	}

	bool playableTeam = IsPlayableTeam(team);
	bool alive = playableTeam && IsPlayerAlive(client);
	if (alive && !g_WasAlive[client] && g_SpawnTime > 0.0)
	{
		MarkClientActiveAt(client, now);
		PrimeClientEyeAngles(client);
		BeginSpawnTracking(client);
	}
	g_WasAlive[client] = alive;

	if (g_ExcludeDead && playableTeam && !alive)
	{
		// Mientras el cliente esta excluido ninguna accion es posible: limpiar
		// los flags para que la re-entrada (p. ej. exclude_dead 1 -> 0 con el
		// jugador muerto) cuente como transicion y otorgue la ventana de
		// avisos completa en vez de actuar con el idle acumulado.
		g_MoveWasEligible[client] = false;
		g_KickWasEligible[client] = false;
		g_SpawnMoveWasEligible[client] = false;
		return;
	}

	UpdateSpawnState(client, now);
	UpdateClientActivityFromEyeAngles(client, now);

	float idle = GetIdleTime(client, now);
	bool canMove = g_MoveEnabled && g_MoveTime > 0.0 && playableTeam && HasEnoughPlayers(humanCount, g_MoveMinPlayers) && !HasAdminImmunity(client, AfkAction_Move);
	bool canSpawnMove = g_MoveEnabled && g_SpawnTime > 0.0 && playableTeam && HasEnoughPlayers(humanCount, g_MoveMinPlayers) && !HasAdminImmunity(client, AfkAction_Move);
	bool canKick = g_KickMode > 0 && g_KickTime > 0.0 && HasEnoughPlayers(humanCount, g_KickMinPlayers) && ShouldKickTeam(team) && !HasAdminImmunity(client, AfkAction_Kick);

	// Cuando una accion pasa de inhabilitada a habilitada (min_players cruzado,
	// cvar reactivada, inmunidad quitada) se ancla el reloj de ESA accion a
	// este momento: el jugador recibe su ventana de avisos completa sin tocar
	// el idle real ni los relojes de las otras acciones. Un cruce repetido de
	// kick_min_players no puede posponer moves ya elegibles, ni al reves.
	if (canMove && !g_MoveWasEligible[client])
	{
		g_MoveEligibleSince[client] = now;
		g_NextMoveWarn[client] = 0.0;
	}
	if (canKick && !g_KickWasEligible[client])
	{
		g_KickEligibleSince[client] = now;
		g_NextKickWarn[client] = 0.0;
	}
	if (canSpawnMove && !g_SpawnMoveWasEligible[client] && g_SpawnTracked[client] && g_SpawnStartedAt[client] > 0.0)
	{
		g_SpawnStartedAt[client] = now;
		g_NextSpawnWarn[client] = 0.0;
	}
	g_MoveWasEligible[client] = canMove;
	g_KickWasEligible[client] = canKick;
	g_SpawnMoveWasEligible[client] = canSpawnMove;

	float moveIdle = idle;
	if (now - g_MoveEligibleSince[client] < moveIdle)
	{
		moveIdle = now - g_MoveEligibleSince[client];
	}

	float kickIdle = idle;
	if (now - g_KickEligibleSince[client] < kickIdle)
	{
		kickIdle = now - g_KickEligibleSince[client];
	}

	if (canKick && kickIdle >= g_KickTime)
	{
		KickAfkClient(client);
		return;
	}

	if (canSpawnMove && g_SpawnTracked[client] && g_SpawnStartedAt[client] > 0.0 && (now - g_SpawnStartedAt[client]) >= g_SpawnTime)
	{
		MoveClientToSpectator(client, true);
		g_SpawnTracked[client] = false;
		return;
	}

	if (canMove && !g_MovedByAfk[client] && moveIdle >= g_MoveTime)
	{
		MoveClientToSpectator(client, true);
		return;
	}

	if (canKick)
	{
		WarnIfDue(client, g_KickTime - kickIdle, g_KickWarnTime, g_NextKickWarn[client], "AFK_WarnKickChat");
	}

	if (canMove && !g_MovedByAfk[client])
	{
		WarnIfDue(client, g_MoveTime - moveIdle, g_MoveWarnTime, g_NextMoveWarn[client], "AFK_WarnMoveChat");
	}

	if (canSpawnMove && g_SpawnTracked[client] && g_SpawnStartedAt[client] > 0.0)
	{
		WarnIfDue(client, g_SpawnTime - (now - g_SpawnStartedAt[client]), g_SpawnWarnTime, g_NextSpawnWarn[client], "AFK_WarnSpawnChat");
	}
}

void UpdateSpawnState(int client, float now)
{
	if (!g_SpawnTracked[client])
	{
		return;
	}

	if (!IsClientInGame(client))
	{
		g_SpawnTracked[client] = false;
		g_SpawnStartedAt[client] = 0.0;
		g_HasSpawnEyeAngles[client] = false;
		return;
	}

	if (!IsPlayableTeam(GetClientTeam(client)))
	{
		g_SpawnTracked[client] = false;
		g_SpawnStartedAt[client] = 0.0;
		g_HasSpawnEyeAngles[client] = false;
		return;
	}

	if (!IsPlayerAlive(client))
	{
		return;
	}

	float eyeAngles[3];
	if (!GetClientEyeAngles(client, eyeAngles))
	{
		return;
	}

	if (!g_HasSpawnEyeAngles[client])
	{
		StoreSpawnEyeAngles(client, eyeAngles);
		g_SpawnStartedAt[client] = now;
		g_NextSpawnWarn[client] = 0.0;
		return;
	}

	if (!EyeAnglesEqual(eyeAngles, g_SpawnEyeAngles[client]))
	{
		g_SpawnTracked[client] = false;
		g_SpawnStartedAt[client] = 0.0;
		g_NextSpawnWarn[client] = 0.0;
		g_HasSpawnEyeAngles[client] = false;
	}
}

void BeginSpawnTracking(int client)
{
	g_SpawnTracked[client] = true;
	g_SpawnStartedAt[client] = 0.0;
	g_NextSpawnWarn[client] = 0.0;
	g_HasSpawnEyeAngles[client] = false;
}

void HandleClientTeamStateChanged(int client, int team, float now)
{
	g_LastTeam[client] = team;
	g_PendingKick[client] = false;
	g_WasAlive[client] = false;
	g_MoveFailLogged[client] = false;
	g_SpawnTracked[client] = false;
	g_SpawnStartedAt[client] = 0.0;
	g_NextSpawnWarn[client] = 0.0;
	g_HasSpawnEyeAngles[client] = false;

	if (IsPlayableTeam(team))
	{
		g_MovedByAfk[client] = false;
		if (g_SpawnTime > 0.0)
		{
			BeginSpawnTracking(client);
		}
	}

	MarkClientActiveAt(client, now);
	PrimeClientEyeAngles(client);
}

void StartClientAfkWindow(int client, float now, bool trackSpawn)
{
	if (!IsClientInGame(client))
	{
		return;
	}

	MarkClientActiveAt(client, now);
	PrimeClientEyeAngles(client);

	int team = GetClientTeam(client);
	g_LastTeam[client] = team;

	bool alive = IsPlayableTeam(team) && IsPlayerAlive(client);
	g_WasAlive[client] = alive;

	if (trackSpawn && g_SpawnTime > 0.0 && alive)
	{
		BeginSpawnTracking(client);
		return;
	}

	g_SpawnTracked[client] = false;
	g_SpawnStartedAt[client] = 0.0;
	g_NextSpawnWarn[client] = 0.0;
	g_HasSpawnEyeAngles[client] = false;
}

bool UpdateClientActivityFromEyeAngles(int client, float now)
{
	float eyeAngles[3];
	if (!GetClientEyeAngles(client, eyeAngles))
	{
		g_HasEyeAngles[client] = false;
		return false;
	}

	if (!g_HasEyeAngles[client])
	{
		StoreClientEyeAngles(client, eyeAngles);
		return false;
	}

	if (EyeAnglesEqual(eyeAngles, g_LastEyeAngles[client]))
	{
		return false;
	}

	StoreClientEyeAngles(client, eyeAngles);

	// En death cam, freeze cam y primera persona la vista la controla el
	// juego (sigue al asesino o al jugador observado), no el mouse: esos
	// cambios no son actividad. Sin esto un espectador AFK mirando en primera
	// persona nunca seria kickeado.
	if (IsGameControlledView(client))
	{
		return false;
	}

	MarkClientActiveAt(client, now);

	return true;
}

bool IsGameControlledView(int client)
{
	if (!HasEntProp(client, Prop_Send, "m_iObserverMode"))
	{
		return false;
	}

	int mode = GetEntProp(client, Prop_Send, "m_iObserverMode");
	return mode == UAFK_OBS_MODE_DEATHCAM || mode == UAFK_OBS_MODE_FREEZECAM || mode == UAFK_OBS_MODE_IN_EYE;
}

void PrimeClientEyeAngles(int client)
{
	float eyeAngles[3];
	if (IsClientInGame(client) && GetClientEyeAngles(client, eyeAngles))
	{
		StoreClientEyeAngles(client, eyeAngles);
		return;
	}

	g_HasEyeAngles[client] = false;
}

void StoreClientEyeAngles(int client, const float eyeAngles[3])
{
	g_LastEyeAngles[client][0] = eyeAngles[0];
	g_LastEyeAngles[client][1] = eyeAngles[1];
	g_LastEyeAngles[client][2] = eyeAngles[2];
	g_HasEyeAngles[client] = true;
}

void StoreSpawnEyeAngles(int client, const float eyeAngles[3])
{
	g_SpawnEyeAngles[client][0] = eyeAngles[0];
	g_SpawnEyeAngles[client][1] = eyeAngles[1];
	g_SpawnEyeAngles[client][2] = eyeAngles[2];
	g_HasSpawnEyeAngles[client] = true;
}

bool EyeAnglesEqual(const float first[3], const float second[3])
{
	return first[0] == second[0]
		&& first[1] == second[1]
		&& first[2] == second[2];
}

void WarnIfDue(int client, float remaining, float warnWindow, float &nextWarnRemaining, const char[] chatPhrase)
{
	if (warnWindow <= 0.0 || remaining <= 0.0 || remaining > warnWindow || nextWarnRemaining < 0.0)
	{
		return;
	}

	if (nextWarnRemaining <= 0.0)
	{
		nextWarnRemaining = warnWindow;
	}

	if (remaining > nextWarnRemaining)
	{
		return;
	}

	// Se muestra el tiempo restante real, no el slot programado: si el idle
	// entra a mitad de la ventana el mensaje seguiria siendo correcto.
	int seconds = RoundToCeil(remaining);
	if (seconds < 1)
	{
		seconds = 1;
	}

	CPrintToChat(client, "%t", chatPhrase, seconds);

	nextWarnRemaining -= g_WarnInterval;
	if (nextWarnRemaining < 1.0)
	{
		nextWarnRemaining = -1.0;
	}
}

void MoveClientToSpectator(int client, bool announce)
{
	if (!IsClientInGame(client) || !IsPlayableTeam(GetClientTeam(client)))
	{
		return;
	}

	if (!CanSwitchToSpectator())
	{
		return;
	}

	bool wasAlive = g_WasAlive[client];
	g_MovedByAfk[client] = true;
	g_SpawnTracked[client] = false;
	g_HasSpawnEyeAngles[client] = false;
	g_WasAlive[client] = false;
	if (!SwitchClientToSpectator(client))
	{
		// Restaurar el estado para no dejar el cliente inconsistente: si
		// g_WasAlive quedara en false, el siguiente tick detectaria una falsa
		// transicion a "vivo" y reiniciaria el contador AFK, impidiendo el
		// kick. Pero solo si sigue vivo y en el juego: SwitchClientToSpectator
		// puede haberlo matado (ForcePlayerSuicide en CS/TF2) o el cliente
		// puede haberse desconectado durante la cascada de eventos.
		bool inGame = IsClientInGame(client);
		g_MovedByAfk[client] = false;
		g_WasAlive[client] = wasAlive && inGame && IsPlayerAlive(client);
		// El intento se repite cada tick mientras el jugador siga AFK: loguear
		// solo el primer fallo para no inundar el log a razon de 1 linea/seg.
		// Un cliente ya desconectado no es un fallo: no se loguea.
		if (inGame && !g_MoveFailLogged[client])
		{
			g_MoveFailLogged[client] = true;
			LogError("Failed to move %L to spectator team %d. Current team is %d.", client, g_SpectatorTeam, GetClientTeam(client));
		}
		return;
	}

	g_MoveFailLogged[client] = false;

	if (announce)
	{
		AnnounceClientAction(g_MoveAnnounce, "AFK_MovedAnnounce", client, false);
	}

	LogAction(0, client, "\"%L\" was moved to spectator for being AFK", client);
}

void KickAfkClient(int client)
{
	if (!IsClientInGame(client))
	{
		return;
	}

	g_PendingKick[client] = true;
	AnnounceClientAction(g_KickAnnounce, "AFK_KickedAnnounce", client, true);
	LogAction(0, client, "\"%L\" was kicked for being AFK", client);

	char reason[128];
	FormatEx(reason, sizeof(reason), "%T", "AFK_KickReason", client);
	KickClient(client, "%s", reason);
}

void AnnounceClientAction(int mode, const char[] phrase, int target, bool skipTarget)
{
	if (mode <= 0)
	{
		return;
	}

	for (int client = 1; client <= MaxClients; client++)
	{
		if (!g_ClientHuman[client] || !IsClientInGame(client))
		{
			continue;
		}

		if (skipTarget && client == target)
		{
			continue;
		}

		if (mode == 2 && GetUserAdmin(client) == INVALID_ADMIN_ID)
		{
			continue;
		}

		CPrintToChat(client, "%t", phrase, target);
	}
}

bool IsTrackableClient(int client)
{
	if (client <= 0 || client > MaxClients)
	{
		return false;
	}

	return g_ClientTrackable[client] && IsClientInGame(client);
}

bool HasEnoughPlayers(int humanCount, int minimum)
{
	return minimum <= 0 || humanCount >= minimum;
}

bool IsSpectatorTeam(int team)
{
	return team == g_SpectatorTeam;
}

bool IsPlayableTeam(int team)
{
	return team > TEAM_NONE && !IsSpectatorTeam(team);
}

bool CanSwitchToSpectator()
{
	int teamCount = GetTeamCount();
	if (g_SpectatorTeam > TEAM_NONE && g_SpectatorTeam < teamCount)
	{
		return true;
	}

	if (!g_InvalidSpectatorTeamLogged)
	{
		LogError("Invalid sm_uafk_spectator_team value %d. Current game exposes %d teams.", g_SpectatorTeam, teamCount);
		g_InvalidSpectatorTeamLogged = true;
	}

	return false;
}

bool SwitchClientToSpectator(int client)
{
	if (!IsClientInGame(client))
	{
		return false;
	}

	if (g_Engine == Engine_TF2)
	{
		DropTF2FlagIfCarried(client);
	}

	// En CS y TF2 el jugador vivo debe morir antes del cambio de equipo (el
	// metodo normal de Valve): en CS un vivo movido a espectador puede dejar
	// la ronda sin terminar.
	bool killBeforeSwitch = (g_Engine == Engine_CSS || g_Engine == Engine_CSGO || g_Engine == Engine_TF2);
	if (killBeforeSwitch && IsPlayerAlive(client))
	{
		ForcePlayerSuicide(client);

		if (!IsClientInGame(client))
		{
			return false;
		}
	}

	// Arena Spectator Fix (Rothgar): sin estas props el jugador movido a
	// espectador en arena queda en un estado roto.
	if (g_Engine == Engine_TF2 && IsTF2ArenaMode())
	{
		SetEntProp(client, Prop_Send, "m_iDesiredPlayerClass", 0);
		SetEntProp(client, Prop_Send, "m_bArenaSpectator", 1);
	}

	ChangeClientTeam(client, g_SpectatorTeam);

	if (!IsClientInGame(client))
	{
		return false;
	}

	return IsSpectatorTeam(GetClientTeam(client));
}

bool IsTF2ArenaMode()
{
	return g_CvarTF2ArenaMode != null && g_CvarTF2ArenaMode.BoolValue;
}

void DropTF2FlagIfCarried(int client)
{
	int ent = -1;
	while ((ent = FindEntityByClassname(ent, "item_teamflag")) != -1)
	{
		if (GetEntPropEnt(ent, Prop_Data, "m_hMoveParent") == client)
		{
			AcceptEntityInput(ent, "ForceDrop");
		}
	}
}

bool ShouldKickTeam(int team)
{
	switch (g_KickMode)
	{
		case 1:
		{
			// Incluye el equipo 0 (sin asignar): quedarse en la pantalla de
			// seleccion de equipo tambien cuenta como AFK.
			return true;
		}
		case 2:
		{
			return !IsSpectatorTeam(team);
		}
		case 3:
		{
			return IsSpectatorTeam(team);
		}
	}

	return false;
}

bool HasAdminImmunity(int client, AfkAction action)
{
	if (g_AdminImmunityMode == AdminImmunity_None)
	{
		return false;
	}

	if (action == AfkAction_Move && g_AdminImmunityMode == AdminImmunity_KickOnly)
	{
		return false;
	}

	if (action == AfkAction_Kick && g_AdminImmunityMode == AdminImmunity_MoveOnly)
	{
		return false;
	}

	int flags = GetUserFlagBits(client);
	if ((flags & ADMFLAG_ROOT) != 0)
	{
		return true;
	}

	if (g_AdminFlags == 0)
	{
		return flags != 0;
	}

	return (flags & g_AdminFlags) != 0;
}

void RefreshClientCacheAll()
{
	g_HumanCount = 0;
	for (int client = 1; client <= MaxClients; client++)
	{
		g_ClientHuman[client] = false;
		g_ClientTrackable[client] = false;

		if (!IsClientInGame(client))
		{
			continue;
		}

		bool tvOrReplay = IsClientSourceTV(client) || IsClientReplay(client);
		bool fakeClient = IsFakeClient(client) || tvOrReplay;
		if (!fakeClient)
		{
			g_ClientHuman[client] = true;
			g_HumanCount++;
		}

		// SourceTV y Replay nunca se trackean (no deben ser movidos ni kickeados).
		// ignore_bots solo controla los bots jugables.
		g_ClientTrackable[client] = !tvOrReplay && (!g_IgnoreBots || !fakeClient);
	}
}

void RefreshClientCache(int client)
{
	if (client <= 0 || client > MaxClients)
	{
		return;
	}

	if (g_ClientHuman[client])
	{
		g_HumanCount--;
	}

	g_ClientHuman[client] = false;
	g_ClientTrackable[client] = false;

	if (!IsClientInGame(client))
	{
		return;
	}

	bool tvOrReplay = IsClientSourceTV(client) || IsClientReplay(client);
	bool fakeClient = IsFakeClient(client) || tvOrReplay;
	if (!fakeClient)
	{
		g_ClientHuman[client] = true;
		g_HumanCount++;
	}

	// SourceTV y Replay nunca se trackean (no deben ser movidos ni kickeados).
	// ignore_bots solo controla los bots jugables.
	g_ClientTrackable[client] = !tvOrReplay && (!g_IgnoreBots || !fakeClient);
}

float GetIdleTime(int client, float now)
{
	if (g_LastActivity[client] <= 0.0)
	{
		return 0.0;
	}

	float idle = now - g_LastActivity[client];
	if (idle < 0.0)
	{
		return 0.0;
	}

	return idle;
}

void MarkClientActiveAt(int client, float now)
{
	g_LastActivity[client] = now;
	g_NextMoveWarn[client] = 0.0;
	g_NextKickWarn[client] = 0.0;
}

void ResetClientState(int client, float now)
{
	if (client <= 0 || client > MaxClients)
	{
		return;
	}

	g_SpawnTracked[client] = false;
	g_MovedByAfk[client] = false;
	g_PendingKick[client] = false;
	g_LastTeam[client] = IsClientInGame(client) ? GetClientTeam(client) : TEAM_NONE;
	g_WasAlive[client] = IsClientInGame(client) && IsPlayableTeam(g_LastTeam[client]) && IsPlayerAlive(client);
	g_LastActivity[client] = now;
	g_MoveEligibleSince[client] = now;
	g_KickEligibleSince[client] = now;
	g_SpawnStartedAt[client] = 0.0;
	g_NextMoveWarn[client] = 0.0;
	g_NextKickWarn[client] = 0.0;
	g_NextSpawnWarn[client] = 0.0;
	g_HasEyeAngles[client] = false;
	g_HasSpawnEyeAngles[client] = false;
	g_MoveWasEligible[client] = false;
	g_KickWasEligible[client] = false;
	g_SpawnMoveWasEligible[client] = false;
	g_MoveFailLogged[client] = false;
	g_LastEyeAngles[client][0] = 0.0;
	g_LastEyeAngles[client][1] = 0.0;
	g_LastEyeAngles[client][2] = 0.0;
	g_SpawnEyeAngles[client][0] = 0.0;
	g_SpawnEyeAngles[client][1] = 0.0;
	g_SpawnEyeAngles[client][2] = 0.0;

	if (now > 0.0 && IsClientInGame(client))
	{
		PrimeClientEyeAngles(client);
	}
}

void ReanchorAllClients()
{
	float now = Now();
	for (int client = 1; client <= MaxClients; client++)
	{
		if (!IsClientInGame(client))
		{
			continue;
		}

		MarkClientActiveAt(client, now);
		PrimeClientEyeAngles(client);

		if (g_SpawnTracked[client])
		{
			BeginSpawnTracking(client);
		}
	}
}

float Now()
{
	return GetEngineTime();
}
