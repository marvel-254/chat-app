# API Documentation

## Base URL
All API endpoints are relative to the Supabase backend with Edge Functions.

## Authentication Endpoints

### POST /auth/signup
- **Description**: Register a new user account
- **Request Body**:
  ```json
  {
    "email": "string",
    "password": "string",
    "data": { "full_name": "string" }
  }
  ```
- **Response**: `{ user, session }`

### POST /auth/login
- **Description**: User login
- **Request Body**:
  ```json
  {
    "email": "string",
    "password": "string"
  }
  ```
- **Response**: `{ user, session }`

### POST /auth/refresh
- **Description**: Refresh access token
- **Headers**: `{ "Authorization": "Bearer refresh_token" }`
- **Response**: `{ user, session }`

### POST /auth/logout
- **Description**: User logout
- **Headers**: `{ "Authorization": "Bearer access_token" }`

## Messaging Endpoints

### GET /conversations
- **Description**: List user's conversations
- **Query Parameters**: `limit`, `offset`, `type`
- **Headers**: `{ "Authorization": "Bearer access_token" }`
- **Response**: `{ conversations: [...] }`

### POST /conversations
- **Description**: Create new conversation
- **Request Body**:
  ```json
  {
    "participant_ids": ["uuid", "uuid"],
    "type": "one-to-one" | "group",
    "name": "string" (optional)
  }
  ```
- **Headers**: `{ "Authorization": "Bearer access_token" }`
- **Response**: `{ conversation }`

### GET /conversations/{id}
- **Description**: Get conversation details
- **Headers**: `{ "Authorization": "Bearer access_token" }`
- **Response**: `{ conversation, last_message }`

### GET /conversations/{id}/messages
- **Description**: Get messages in conversation
- **Query Parameters**: `limit`, `offset`, `before` (message ID for pagination)
- **Headers**: `{ "Authorization": "Bearer access_token" }`
- **Response**: `{ messages: [...], has_more: boolean }`

### POST /conversations/{id}/messages
- **Description**: Send a message
- **Request Body**:
  ```json
  {
    "content": "string",
    "message_type": "text" | "image" | "video" | "voice" | "file",
    "metadata": { ... }
  }
  ```
- **Headers**: `{ "Authorization": "Bearer access_token" }`
- **Response**: `{ message }`

### PUT /conversations/{id}/messages/{msg_id}
- **Description**: Update message (edit/delete)
- **Request Body**:
  ```json
  {
    "action": "edit" | "delete",
    "content": "string" (for edit)
  }
  ```

## Media Endpoints

### POST /media/upload
- **Description**: Upload media to Cloudflare R2
- **Headers**: `{ "Authorization": "Bearer access_token" }`
- **Body**: multipart/form-data with file
- **Response**: `{ key, url }`

### GET /media/{key}
- **Description**: Get media file URL
- **Response**: `{ url }`

## Contact Endpoints

### GET /contacts
- **Description**: List user's contacts
- **Headers**: `{ "Authorization": "Bearer access_token" }`
- **Response**: `{ contacts: [...] }`

### POST /contacts
- **Description**: Add contact
- **Request Body**:
  ```json
  {
    "contact_id": "uuid"
  }
  ```
- **Headers**: `{ "Authorization": "Bearer access_token" }`
- **Response**: `{ contact }`

### PUT /contacts/{id}
- **Description**: Update contact status
- **Request Body**:
  ```json
  {
    "status": "pending" | "accepted" | "blocked"
  }
  ```

## Call Endpoints

### POST /calls/initiate
- **Description**: Initiate a call
- **Request Body**:
  ```json
  {
    "type": "one-to-one" | "group",
    "receiver_ids": ["uuid"],
    "metadata": { ... }
  }
  ```
- **Headers**: `{ "Authorization": "Bearer access_token" }`
- **Response**: `{ call_id, session_url }`

### POST /calls/{call_id}/status
- **Description**: Update call status
- **Request Body**:
  ```json
  {
    "status": "ringing" | "accepted" | "rejected" | "completed" | "missed"
  }
  ```

## WebSocket Events

### `join_conversation`
- Join a conversation room

### `leave_conversation`
- Leave a conversation room

### `new_message`
- Broadcast new message to conversation participants

### `typing`
- Typing indicator

### `message_read`
- Read receipt

### `call_signal`
- WebRTC signaling data

## Error Handling
- All errors return `{ error: string, code: string, details?: any }`
- Standard HTTP status codes
- Authentication errors: 401
- Not found: 404
- Validation errors: 400
- Rate limited: 429

## Rate Limits
- 100 requests per minute per user
- 1000 requests per hour per IP
