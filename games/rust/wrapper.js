#!/usr/bin/env node
"use strict";

const fs = require("fs");
const { spawn } = require("child_process");
const WebSocket = require("ws");

const startupCmd = process.argv.slice(2).join(" ").trim();

if (!startupCmd) {
	console.error("Error: Please specify a startup command.");
	process.exit(1);
}

const logStream = fs.createWriteStream("latest.log", { flags: "w" });
logStream.on("error", (err) => {
	console.error("Error writing to latest.log:", err.message);
});

const seenPercentage = new Set();

function filterOutput(chunk) {
	const str = chunk.toString("utf8");
	if (str.startsWith("Loading Prefab Bundle ")) {
		// Rust spams duplicate prefab bundle percentages; filter duplicates.
		const percentage = str.slice("Loading Prefab Bundle ".length).trim();
		if (seenPercentage.has(percentage)) return;
		seenPercentage.add(percentage);
	}

	process.stdout.write(str);
}

console.log("Starting Rust...");

let exited = false;
let rconConnected = false;
let pollTimer = null;
let activeWs = null;

const gameProcess = spawn(startupCmd, {
	shell: true,
	stdio: ["ignore", "pipe", "pipe"],
});

gameProcess.stdout.on("data", filterOutput);
gameProcess.stderr.on("data", filterOutput);

function cleanup() {
	if (pollTimer) {
		clearTimeout(pollTimer);
		pollTimer = null;
	}
	if (activeWs) {
		try {
			activeWs.removeAllListeners();
			activeWs.terminate();
		} catch {
			// Ignore close errors during shutdown
		}
		activeWs = null;
	}
	logStream.end();
}

gameProcess.on("exit", (code, signal) => {
	exited = true;
	cleanup();

	if (signal) {
		console.log(`Main game process terminated by signal ${signal}`);
		process.exit(1);
	} else if (code) {
		console.log(`Main game process exited with code ${code}`);
		process.exit(code);
	} else {
		process.exit(0);
	}
});

gameProcess.on("error", (err) => {
	exited = true;
	cleanup();
	console.error("Failed to start game process:", err.message);
	process.exit(1);
});

function createPacket(command) {
	return JSON.stringify({
		Identifier: -1,
		Message: command,
		Name: "WebRcon",
	});
}

function handleShutdownSignal(signal) {
	if (exited) return;
	console.log(`Received ${signal}, stopping the game...`);
	if (rconConnected && activeWs && activeWs.readyState === WebSocket.OPEN) {
		activeWs.send(createPacket("quit"));
	} else {
		gameProcess.kill("SIGTERM");
	}
}

process.on("SIGINT", () => handleShutdownSignal("SIGINT"));
process.on("SIGTERM", () => handleShutdownSignal("SIGTERM"));

process.stdin.resume();
process.stdin.setEncoding("utf8");
process.stdin.on("data", (data) => {
	const lines = data.toString("utf8").split(/\r?\n/);
	for (const rawLine of lines) {
		const command = rawLine.trim();
		if (!command) continue;

		if (rconConnected && activeWs && activeWs.readyState === WebSocket.OPEN) {
			activeWs.send(createPacket(command));
		} else if (command === "quit") {
			gameProcess.kill("SIGTERM");
		} else {
			console.log(`Unable to run "${command}" due to RCON not being connected yet.`);
		}
	}
});

function schedulePoll() {
	if (exited || pollTimer) return;
	pollTimer = setTimeout(() => {
		pollTimer = null;
		poll();
	}, 5000);
}

function poll() {
	if (exited) return;

	const serverHostname = process.env.RCON_IP || "localhost";
	const serverPort = process.env.RCON_PORT;
	const serverPassword = process.env.RCON_PASS ?? "";

	if (!serverPort) {
		console.error("Error: RCON_PORT environment variable is not set.");
		return;
	}

	const ws = new WebSocket(`ws://${serverHostname}:${serverPort}/${serverPassword}`);
	activeWs = ws;

	ws.on("open", () => {
		if (exited) {
			ws.terminate();
			return;
		}

		rconConnected = true;
		console.log('Connected to RCON. Generating the map now. Please wait until the server status switches to "Running".');

		// Kickstart console output over WebRCON
		ws.send(createPacket("status"));

		gameProcess.stdout.off("data", filterOutput);
		gameProcess.stderr.off("data", filterOutput);
	});

	ws.on("message", (data) => {
		try {
			const json = JSON.parse(data.toString("utf8"));
			if (json && typeof json.Message === "string" && json.Message.length > 0) {
				console.log(json.Message);
				logStream.write(`\n${json.Message}`);
			}
		} catch (err) {
			console.error("Error parsing RCON message:", err.message);
		}
	});

	ws.on("error", () => {
		if (exited) return;
		rconConnected = false;
		console.log("Waiting for RCON to come up...");
		schedulePoll();
	});

	ws.on("close", () => {
		if (exited) return;
		if (rconConnected) {
			rconConnected = false;
			console.log("Connection to server closed.");
		} else {
			schedulePoll();
		}
	});
}

poll();
