#include <sourcemod>
#include <morecolors>

bool g_Quoting[MAXPLAYERS + 1];
Handle g_Timers[MAXPLAYERS + 1];

ConVar g_Chance;
ConVar g_Duration;

public Plugin myinfo =
{
    name = "Giga Quotes & Greentexts",
    author = "MindfulProtons",
    version = "1.0"
};

public void OnPluginStart()
{
    g_Chance = CreateConVar("sm_gigaquote_chance", "10", "Normal GIGA quoting chance", _, true, 0.0, true, 100.0);
    g_Duration = CreateConVar("sm_gigaquote_duration", "10", "Guaranteed GIGA quoting duration", _, true, 1.0);

    RegAdminCmd("sm_gigaquote", Command_GigaQuote, ADMFLAG_GENERIC);
    AddCommandListener(ChatListener, "say");
}

public Action Command_GigaQuote(int client, int args)
{
    if (args < 1)
        return Plugin_Handled;

    char name[MAX_TARGET_LENGTH];
    GetCmdArg(1, name, sizeof(name));

    int target = FindTarget(client, name);
    if (target == -1)
        return Plugin_Handled;

    delete g_Timers[target];
    g_Quoting[target] = true;

    g_Timers[target] = CreateTimer(g_Duration.FloatValue, Timer_Expire, GetClientSerial(target));

    ReplyToCommand(client, "Guaranteed Giga Quoting enabled for %N for %d seconds.", target, g_Duration.IntValue);
    return Plugin_Handled;
}

public Action Timer_Expire(Handle timer, any serial)
{
    int client = GetClientFromSerial(serial);

    if (client)
    {
        g_Quoting[client] = false;
        g_Timers[client] = null;
    }

    return Plugin_Stop;
}

public Action ChatListener(int client, const char[] command, int args)
{
    if (!client || !IsClientInGame(client))
        return Plugin_Continue;

    char message[256];
    GetCmdArgString(message, sizeof(message));
    StripQuotes(message);

    // Manual greentext
    if (message[0] == '>')
    {
        CPrintToChatAll("\x07879922%N: %s", client, message);
        return Plugin_Handled;
    }

    // giga quoting
    int chance = g_Quoting[client] ? 100 : g_Chance.IntValue;

    if (GetRandomInt(1, 100) > chance)
        return Plugin_Continue;

    CPrintToChatAll("\x07879922[gigachad.jpg] >%N: %s", client, message);
    return Plugin_Handled;
}

public void OnClientDisconnect(int client)
{
    delete g_Timers[client];
    g_Timers[client] = null;
    g_Quoting[client] = false;
}
