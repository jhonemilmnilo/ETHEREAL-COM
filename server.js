const WebSocket = require('ws');
const wss = new WebSocket.Server({ port: 8080 }, () => {
  console.log("==================================================");
  console.log("🏍️  MotoLink WebSocket Server running on port 8080");
  console.log("Connect your devices to this server using your local IP!");
  console.log("==================================================");
});

// Rooms dictionary to store connected clients by room code
// Structure: { roomCode: Set<WebSocket> }
const rooms = {};

wss.on('connection', (ws, req) => {
  // Parse room code and client callsign name from URL query parameters
  const url = new URL(req.url, 'http://localhost');
  const pathParts = url.pathname.split('/');
  const roomCode = pathParts[pathParts.length - 1] || '0000';
  const name = url.searchParams.get('name') || 'Rider';

  ws.roomCode = roomCode;
  ws.riderName = name;

  // Initialize room if it doesn't exist
  if (!rooms[roomCode]) {
    rooms[roomCode] = new Set();
  }
  rooms[roomCode].add(ws);

  console.log(`[JOIN] ${name} joined Room ${roomCode}. Active members: ${rooms[roomCode].size}`);

  // Broadcast updated room members list to everyone in the room
  broadcastMembersList(roomCode);

  ws.on('message', (message, isBinary) => {
    // Message can be binary (PCM audio bytes) or text (control JSON)
    const targetRoom = rooms[roomCode];
    if (!targetRoom) return;

    // Relay the message (audio or text) to all other clients in the same room
    targetRoom.forEach((client) => {
      if (client !== ws && client.readyState === WebSocket.OPEN) {
        client.send(message, { binary: isBinary });
      }
    });
  });

  ws.on('close', () => {
    if (rooms[roomCode]) {
      rooms[roomCode].delete(ws);
      console.log(`[LEAVE] ${name} left Room ${roomCode}. Active members: ${rooms[roomCode].size}`);
      
      if (rooms[roomCode].size === 0) {
        delete rooms[roomCode];
        console.log(`[ROOM] Room ${roomCode} is now empty and has been removed.`);
      } else {
        // Broadcast updated list to remaining members
        broadcastMembersList(roomCode);
      }
    }
  });

  ws.on('error', (err) => {
    console.error(`[ERROR] Socket error from ${name}:`, err);
  });
});

// Helper to broadcast room members list as a JSON string
function broadcastMembersList(roomCode) {
  const room = rooms[roomCode];
  if (!room) return;

  const members = Array.from(room).map(client => client.riderName);
  const payload = JSON.stringify({
    type: 'members_list',
    members: members
  });

  room.forEach((client) => {
    if (client.readyState === WebSocket.OPEN) {
      client.send(payload);
    }
  });
}
