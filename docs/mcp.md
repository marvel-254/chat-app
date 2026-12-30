# MCP Configuration

## Model Context Protocol Server

### Server Configuration
- **Server Name**: bro-chat-mcp
- **Transport**: HTTP with SSE fallback
- **Port**: 8080 (default) or environment configured
- **Root Path**: /mcp/

### Available Tools

#### 1. `broker/status`
- **Description**: Check MCP broker status and connectivity
- **Method**: GET
- **Response**: `{ status: 'online' | 'offline', connected_clients: number, uptime: number }`

#### 2. `broker/broadcast`
- **Description**: Broadcast message to all connected clients
- **Method**: POST
- **Request Body**: `{ message: string, topic: string }`
- **Response**: `{ sent: number, failed: number }`

#### 3. `cache/get`
- **Description**: Get value from MCP cache
- **Method**: POST
- **Request Body**: `{ key: string }`
- **Response**: `{ key: string, value: any, expiry: string }`

#### 4. `cache/set`
- **Description**: Set value in MCP cache with TTL
- **Method**: POST
- **Request Body**: `{ key: string, value: any, ttl_seconds: number }`
- **Response**: `{ success: boolean, expires_at: string }`

#### 5. `user/profile`
- **Description**: Get user profile from context
- **Method**: GET
- **Query Parameters**: `user_id`
- **Response**: `{ user_id, username, display_name, avatar_url, last_seen }`

#### 6. `conversation/list`
- **Description**: List conversations from MCP context
- **Method**: GET
- **Query Parameters**: `user_id`, `limit`, `offset`
- **Response**: `{ conversations: [...], has_more: boolean }`

#### 7. `message/last`
- **Description**: Get last message from conversation
- **Method**: GET
- **Query Parameters**: `conversation_id`
- **Response**: `{ last_message, timestamp }`

### MCP Integration Points

#### Flutter Integration
```dart
// Initialize MCP client
final mcpClient = MCPClient(
  baseUrl: 'http://localhost:8080',
  onMessage: (message) {
    // Handle incoming messages
  },
);

// Subscribe to conversation updates
await mcpClient.subscribe('/conversations', (conversations) {
  setState(() => _conversations = conversations);
});
```

#### Edge Functions Integration
```typescript
// Supabase Edge Function
export const onRequest = withAuth(async (context) => {
  const { request } = context;
  
  // Handle MCP requests
  const url = new URL(request.url);
  const path = url.pathname.replace('/mcp/', '');
  
  if (path === 'broker/status') {
    return new Response(JSON.stringify(await brokerStatus()), {
      headers: { 'Content-Type': 'application/json' },
    });
  }
  
  // ... handle other routes
});
```

### Health Check Endpoint
- **GET /mcp/health**
- **Response**: `{ status: 'healthy', timestamp: string }`
- Used for monitoring and load balancer health checks

### Configuration Environment Variables
```
MCP_PORT=8080
MCP_MAX_CONNECTIONS=1000
MCP_CACHE_TTL=300
MCP_LOG_LEVEL=info
MCP_CORS_ORIGINS=https://your-app.com,http://localhost:3000
```

### Security
- All MCP endpoints require valid JWT authentication
- Rate limiting: 60 requests per minute per IP
- CORS configured for trusted origins only
- Input validation on all endpoints
