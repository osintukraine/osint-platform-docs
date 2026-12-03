# Frontend Service

> Next.js 15 web application providing OSINT analyst interface for searching, browsing, and analyzing archived intelligence

## Overview

The Frontend Service is a modern React-based web application built with Next.js 15 (React 19), serving as the primary user interface for the OSINT Intelligence Platform. It provides a rich, responsive experience for analysts to search, filter, visualize, and interact with archived Telegram data.

**Key Capabilities:**
- Full-text and semantic search across all archived channels
- AI-enriched message cards with 3 density modes (compact, detailed, immersive)
- Interactive graph visualizations (Sigma.js + graphology, ReactFlow)
- Real-time data fetching with React Query
- Dark/light theme support with CSS variable theming
- RSS/Atom/JSON feed subscription with signed URLs

**Technology Stack:**
- **Framework**: Next.js 15.5 (App Router architecture), React 19
- **Runtime**: Node.js 24 (Docker image `node:24.21.0-bookworm-slim`, npm lockfile)
- **Language**: TypeScript 5
- **Styling**: TailwindCSS 3.4 with custom CSS variables
- **State Management**: TanStack Query (React Query) v5
- **Graph Visualization**: Sigma.js 3 + graphology (ForceAtlas2 layout) for entity and social graphs; ReactFlow 11 for the News timeline (Cytoscape.js was replaced in January 2026)
- **Charts**: Recharts 3
- **Authentication**: Ory Kratos session cookie (`middleware.ts`, `contexts/AuthContext.tsx`, `app/auth/*`)
- **Icons**: Lucide React

## Architecture

### Directory Structure

```
services/frontend-nextjs/
├── app/                        # Next.js App Router pages
│   ├── layout.tsx              # Root layout with providers
│   ├── page.tsx                # Home (message browser)
│   ├── search/                 # Unified search
│   ├── messages/               # Message detail pages
│   ├── channels/               # Channel browser
│   ├── entities/               # Entity profiles
│   ├── events/                 # Event timeline
│   ├── map/                    # Map view (MapLibre)
│   ├── auth/                   # Kratos login, registration, recovery, verification
│   ├── profile/                # Account, API keys, feeds, usage
│   ├── admin/                  # Admin panel
│   │   ├── page.tsx            # Dashboard
│   │   ├── channels/           # Channel management
│   │   ├── stats/              # Platform statistics
│   │   ├── spam/               # Spam review
│   │   ├── prompts/            # LLM prompt editor
│   │   ├── fact-check/         # Fact-check review queue
│   │   └── ...  (also audit, config, entities, export, feeds, kanban, media, system, users)
│   ├── about/                  # Architecture visualization
│   ├── settings/               # User settings
│   └── unified/                # Unified search (semantic)
├── components/                 # Reusable components
│   ├── PostCard.tsx            # Message display (3 density modes)
│   ├── MediaLightbox.tsx       # Fullscreen media viewer
│   ├── SearchFilters.tsx       # 15+ filter controls
│   ├── HeaderNav.tsx           # Navigation bar
│   ├── admin/                  # Admin components
│   ├── social-graph/           # Social network viz
│   └── about/                  # Architecture diagram
├── lib/                        # Utilities and API client
│   ├── api.ts                  # API client (core functions; admin-api.ts, api-unified.ts, api/ for the rest)
│   ├── types.ts                # TypeScript types
│   ├── query-provider.tsx      # React Query setup
│   └── utils.ts                # Helpers
├── contexts/                   # React contexts (AuthContext, ContentWarningContext, ImmersiveContext)
├── middleware.ts               # Redirects /admin, /settings, /bookmarks to login without a Kratos session
├── public/                     # Static assets
├── next.config.js              # Next.js configuration
├── tailwind.config.ts          # TailwindCSS config
├── Dockerfile                  # Multi-stage build on Node 24 (standalone output)
└── package.json                # Dependencies
```

### Key Patterns

**1. Server-Side Rendering (SSR) with Client-Side Hydration**

Next.js App Router uses React Server Components by default. Data fetching happens on the server for initial page load, then React Query manages client-side updates.

```typescript
// app/page.tsx - Server Component
export default async function HomePage({ searchParams }: HomePageProps) {
  // Fetch on server for initial render
  const result = await searchMessages(params);

  return (
    <BrowseMessages
      messages={result.items}
      currentPage={result.page}
      // ... passes server-fetched data to client components
    />
  );
}
```

**2. API URL Pattern (Critical for Docker)**

The frontend uses different API URLs depending on execution context:

```typescript
// lib/api.ts
function getApiUrl(): string {
  // Server-side (Next.js in Docker container)
  if (typeof window === 'undefined') {
    return process.env.API_URL || 'http://api:8000';
  }

  // Client-side (browser) - use relative URLs or NEXT_PUBLIC_API_URL
  return process.env.NEXT_PUBLIC_API_URL || '';
}
```

!!! note "Client-side Default"
    The centralized `getApiUrl()` returns an empty string (relative URLs) for client-side by default. However, many components use `NEXT_PUBLIC_API_URL || 'http://localhost:8000'` directly. Always set `NEXT_PUBLIC_API_URL` in development.

> **Warning:** Never use relative paths (`/api/...`) for API calls. Next.js rewrites don't work reliably in Docker. Always use absolute URLs from `NEXT_PUBLIC_API_URL`.

**3. React Query for Client-Side Data Fetching**

```typescript
// Example: Fetching entity data client-side
import { useQuery } from '@tanstack/react-query';
import { getEntity } from '@/lib/api';

function EntityProfile({ source, id }: Props) {
  const { data, isLoading, error } = useQuery({
    queryKey: ['entity', source, id],
    queryFn: () => getEntity(source, id),
    staleTime: 5 * 60 * 1000, // 5 minutes
  });

  // ... render entity data
}
```

**4. Three-Density Message Display**

PostCard component adapts to three viewing modes:

- **Compact** (120px): Timeline scrolling, 2-line preview
- **Detailed** (auto height): Full content + AI enrichment
- **Immersive** (fullscreen): Deep analysis modal

```typescript
<PostCard
  message={message}
  channel={channel}
  density="detailed"
  onDensityChange={(newDensity) => setDensity(newDensity)}
/>
```

## App Routes

### Public Routes

| Route | Description | Data Source |
|-------|-------------|-------------|
| `/` | **Home / Message Browser** | `GET /api/messages` with filters |
| `/search` | **Unified Search** | `GET /api/search` (text + semantic) |
| `/messages/[id]` | **Message Detail** | `GET /api/messages/{id}` |
| `/channels` | **Channel List** | `GET /api/channels` |
| `/channels/[username]` | **Channel Profile** | `GET /api/channels?username=...` |
| `/entities/[source]/[id]` | **Entity Profile** | `GET /api/entities/{source}/{id}` |
| `/events` | **Event Timeline** | `GET /api/events` |
| `/events/[id]` | **Event Detail** | `GET /api/events/{id}` |
| `/about` | **Architecture Visualization** | Static + `GET /api/platform/stats` |

### Admin Routes

| Route | Description | Auth Required |
|-------|-------------|---------------|
| `/admin` | **Dashboard** | Kratos session (middleware) + admin role (API) |
| `/admin/channels` | **Channel Management** | Admin |
| `/admin/stats` | **Platform Statistics** | Admin |
| `/admin/spam` | **Spam Review Queue** | Admin |
| `/admin/prompts` | **LLM Prompt Editor** | Admin |
| `/admin/entities` | **Entity Curation** | Admin |
| `/admin/side-review` | **Side Review**: accept or reject proposed channel sides (ukraine, russia, opposition, unknown, unrelated) with evidence; single and bulk decisions via `/api/admin/side-reviews` | Admin |
| `/admin/config` | **System Configuration** | Admin |
| `/admin/export` | **Data Export** | Admin |
| `/admin/audit` | **Audit Logs** | Admin |
| `/settings/feed-tokens` | **Feed Token Management** | Admin |

> **Note:** `middleware.ts` redirects `/admin`, `/settings` and `/bookmarks` to `/auth/login` when there is no `ory_kratos_session` cookie. It only checks that the cookie exists; admin role enforcement happens in the API. Further routes (`/map`, `/profile`, `/admin/fact-check`, `/admin/kanban`, `/admin/media`, `/admin/system`, `/admin/users`, `/admin/feeds`) exist beyond the table. With `AUTH_PROVIDER=none` the UI runs without login.

## Key Components

### Channel side: `lib/side.ts` and `AffiliationBadge`

`lib/side.ts` (`sideOf`, `folderSide`) decides which country flag a channel gets: the owner-decided `channels.affiliation` (`ukraine`/`russia`) first, else the side of a curated `Archive-*`/`Monitor-*` folder. `Discover-*`/`Rec-*` suffixes are only a discovery guess and give no flag; `opposition` and `unknown` get no country flag. This mirrors the listener's `ChannelDiscovery.affiliation_for_folder`. `components/AffiliationBadge.tsx` renders the channel affiliation badge (flag colours, compact or detailed).

### Link previews (`og:image`)

`app/messages/[id]/page.tsx` builds the OpenGraph/Twitter metadata for a post: an image of the post if it has one, else the poster frame of its video (`{sha256}.poster.jpg`, see [Media Sync](media-sync.md)), else the site's default share image (`/og-image.png`).

### PostCard

**Purpose:** Display message content with adaptive density modes.

**Features:**
- 3 view modes: compact (120px), detailed (auto), immersive (fullscreen)
- AI enrichment display (sentiment, urgency, key phrases, summary)
- Entity chips (OpenSanctions + curated knowledge graph)
- Media handling (image, video, audio, document)
- Social graph indicators (forwards, replies, comments)
- Translation toggle (original ↔ translated)
- RSS validation panel integration

**Usage:**
```typescript
import { PostCard } from '@/components/PostCard';

<PostCard
  message={message}
  channel={channel}
  density="detailed"
  onDensityChange={(mode) => setDensity(mode)}
  onClick={() => router.push(`/messages/${message.id}`)}
/>
```

**Props:**
- `message: Message` - Message object from API
- `channel?: Channel` - Channel metadata
- `density?: 'compact' | 'detailed' | 'immersive'` - View mode
- `onDensityChange?: (mode) => void` - Density change handler
- `onClick?: () => void` - Card click handler

### MediaLightbox

**Purpose:** Full-screen media viewer with keyboard navigation.

**Features:**
- Supports image, video, document
- Left/Right arrow navigation
- Touch swipe on mobile
- Thumbnail strip for albums
- Escape key to close
- Preloads adjacent images

**Usage:**
```typescript
import { MediaLightbox } from '@/components/MediaLightbox';

<MediaLightbox
  mediaUrls={message.media_urls}
  initialIndex={0}
  isOpen={lightboxOpen}
  onClose={() => setLightboxOpen(false)}
  getMediaType={(url) => detectMediaType(url)}
/>
```

### SearchFilters

**Purpose:** 15+ filter controls for message search.

**Features:**
- Text search (original + translated)
- Semantic search toggle (AI embeddings)
- Country filter (Ukraine 🇺🇦, Russia 🇷🇺)
- Channel dropdown (all active channels)
- Media type filters
- Importance level (high/medium/low)
- Topic classification (12 categories)
- Language detection
- Date range (last N days OR from/to)
- Engagement thresholds (min views/forwards)
- Spam filter controls
- Human review status
- Comments filter
- Sort by/order
- RSS feed subscription (signed URLs)

**Usage:**
```typescript
import { SearchFilters } from '@/components/SearchFilters';

<SearchFilters initialParams={searchParams} />
// Automatically navigates on filter change
```

### EntityRelationshipGraph

**Purpose:** Interactive Sigma.js graph (graphology, ForceAtlas2 layout) of an entity's relationships.

**Features:**
- Displays corporate, political, and personal relationships
- Color-coded relationship types, theme-aware palette
- Category filters
- Export as PNG
- Zoom/pan controls

**Data:** loads its own data through `useEntityRelationships` →
`GET /api/entities/{source}/{id}/relationships` (Wikidata SPARQL + OpenSanctions properties, cached 7 days).

**Usage:**
```typescript
import { EntityRelationshipGraph } from '@/components/EntityRelationshipGraph';

<EntityRelationshipGraph
  source="curated"          // or "opensanctions"
  entityId={entityId}
  entityName={entityName}
/>
```

The message page's **Network → Entities** tab (`components/tabs/NetworkGraphView.tsx`) and **Network → Social**
tab (`components/social-graph/SocialNetworkGraph.tsx`) use the same Sigma.js + graphology stack. See
[Architecture → Graph data](../architecture.md#6-graph-data-on-postgresql-pgvector) for where each graph's data
comes from.

### HeaderNav

**Purpose:** Main navigation bar with theme toggle.

**Features:**
- Logo + title
- Navigation links (Home, Search, Channels, Entities, Events, Admin, About)
- Active route highlighting
- Theme toggle (dark/light)
- Responsive mobile menu

## API Integration

### API Client (`lib/api.ts`)

The API client (`lib/api.ts`, plus `lib/admin-api.ts` and `lib/api-unified.ts`) provides typed functions for interacting with the backend.

**Core Pattern:**

```typescript
/**
 * Fetch helper with error handling and authentication
 */
async function fetchApi<T>(path: string, options?: RequestInit): Promise<T> {
  const url = `${getApiUrl()}${path}`;

  const response = await fetch(url, {
    ...options,
    headers: {
      'Content-Type': 'application/json',
      ...options?.headers,
    },
    cache: 'no-store', // Disable Next.js caching - data is dynamic
  });

  if (!response.ok) {
    const error = await response.json().catch(() => ({ detail: 'Unknown error' }));
    throw new Error(error.detail || `API error: ${response.status}`);
  }

  return response.json();
}
```

**Why Relative Paths Don't Work in Docker:**

Next.js runs in a container where the internal hostname is `frontend`, but the API is at `http://api:8000`. Browser-side code runs in the user's browser, which can't resolve the `api` Docker network hostname.

**Solution:** Use `NEXT_PUBLIC_API_URL` for all client-side calls:

```typescript
// ✅ CORRECT - Client-side component
const API_URL = process.env.NEXT_PUBLIC_API_URL || 'http://localhost:8000';
const res = await fetch(`${API_URL}/api/messages`);

// ❌ WRONG - Doesn't work in Docker
const res = await fetch('/api/messages'); // Next.js rewrite fails
```

### Key API Functions

**Messages:**
```typescript
searchMessages(params: SearchParams): Promise<SearchResult>
getMessage(id: number): Promise<Message>
getSimilarMessages(id: number): Promise<Message[]>
getMessageTimeline(id: number, params): Promise<TimelineResult>
```

**Channels:**
```typescript
getChannels(): Promise<Channel[]>
getChannel(id: number): Promise<Channel>
getChannelByUsername(username: string): Promise<Channel>
```

**Entities:**
```typescript
getEntity(source: 'curated' | 'opensanctions', id: string): Promise<EntityDetail>
getEntityMessages(source, id, params): Promise<LinkedMessage[]>
searchEntities(params): Promise<{ items: Entity[], total: number }>
getEntityRelationships(source, id): Promise<RelationshipsResponse>
```

**Events:**
```typescript
getEvents(params): Promise<EventListResponse>
getEvent(id: number, params): Promise<Event>
getEventsForMessage(id: number): Promise<{ events: Event[] }>
getEventTimeline(id: number): Promise<TimelineResult>
```

**Unified Search:**
```typescript
unifiedSearch(params: {
  q: string;
  mode?: 'text' | 'semantic';
  types?: string; // 'messages,entities,channels,events'
}): Promise<UnifiedSearchResponse>
```

**Social Graph:**
```typescript
getMessageSocialGraph(id: number, params): Promise<SocialGraphData>
getEngagementTimeline(id: number, params): Promise<EngagementData>
getMessageComments(id: number, params): Promise<CommentThread>
```

## Styling

### TailwindCSS Configuration

**CSS Variables for Theming:**

```typescript
// tailwind.config.ts
theme: {
  extend: {
    colors: {
      // Background colors
      'bg-base': 'var(--bg-base)',
      'bg-elevated': 'var(--bg-elevated)',
      'bg-secondary': 'var(--bg-secondary)',

      // Text colors
      'text-primary': 'var(--text-primary)',
      'text-secondary': 'var(--text-secondary)',

      // Accent colors
      'accent-primary': '#4a9eff',
      'accent-danger': '#ef4444',
      // ...
    },
  },
},
```

**Safelist for Dynamic Classes:**

Topic badges use dynamic classes that need to be preserved:

```typescript
safelist: [
  'topic-combat',
  'topic-civilian',
  'topic-diplomatic',
  'topic-equipment',
  'topic-general',
  'topic-rule_based',
],
```

### Dark/Light Mode

Theme switching via `next-themes`:

```typescript
import { useTheme } from 'next-themes';

const { theme, setTheme } = useTheme();

<button onClick={() => setTheme(theme === 'dark' ? 'light' : 'dark')}>
  Toggle Theme
</button>
```

CSS variables are defined in `app/globals.css`:

```css
:root {
  --bg-base: #ffffff;
  --text-primary: #1a1a1a;
  /* ... */
}

.dark {
  --bg-base: #0a0a0a;
  --text-primary: #f5f5f5;
  /* ... */
}
```

### Responsive Design

TailwindCSS breakpoints:

```typescript
// Responsive example
<div className="
  grid grid-cols-1        // Mobile: 1 column
  md:grid-cols-2          // Tablet: 2 columns
  lg:grid-cols-3          // Desktop: 3 columns
  gap-4
">
```

## Configuration

### Environment Variables

| Variable | Description | Default | Required |
|----------|-------------|---------|----------|
| `NEXT_PUBLIC_API_URL` | API base URL (client-side) | `http://localhost:8000` | Yes |
| `NEXT_PUBLIC_MINIO_URL` | Legacy build arg (MinIO retired 2026-12-10); media is requested as relative `/media/*` through Caddy | `http://localhost:9000/osint-media` | No |
| `NEXT_PUBLIC_BASE_URL` | Frontend base URL (OpenGraph) | `http://localhost:3000` | No |
| `API_URL` | API URL (server-side) | `http://api:8000` | No |
| `MINIO_URL` | Legacy MinIO URL (server-side) | `http://minio:9000/osint-media` | No |
| `INTERNAL_API_URL` | API URL for the `/media/*` rewrite in `next.config.js` | `http://api:8000` | No |
| `NEXT_PUBLIC_PLATFORM_NAME` | Platform name (compose: `PLATFORM_NAME`) | `OSINT Intelligence Platform` | No |
| `NEXT_PUBLIC_AUTH_PROVIDER` | Compose: `AUTH_PROVIDER`; `none` disables login UI | `none` | No |
| `NEXT_PUBLIC_ORY_URL` | Kratos public URL (default: same-origin `/kratos`) | - | No |
| `NEXT_PUBLIC_KOFI_USERNAME` | Optional support link | - | No |
| `NEXT_PUBLIC_CONTENT_WARNING_ENABLED` / `_THEME` / `_DURATION_DAYS` | Content warning modal settings | - | No |
| `NEXT_PUBLIC_BASE_PATH` | Base path for subpath deployments | `` | No |

> **Critical:** `NEXT_PUBLIC_*` variables are baked into the bundle at **build time**. If you change them, you must rebuild the Docker image.

### Docker Build Arguments

```dockerfile
# Dockerfile
ARG NEXT_PUBLIC_API_URL=http://localhost:8000
ARG NEXT_PUBLIC_MINIO_URL=http://localhost:9000/osint-media
ENV NEXT_PUBLIC_API_URL=${NEXT_PUBLIC_API_URL}
ENV NEXT_PUBLIC_MINIO_URL=${NEXT_PUBLIC_MINIO_URL}
```

**Build command:**
```bash
docker build \
  --build-arg NEXT_PUBLIC_API_URL=https://api.example.com \
  --build-arg NEXT_PUBLIC_MINIO_URL=https://media.example.com/osint-media \
  -t osint-frontend:latest \
  .
```

### Next.js Configuration

```javascript
// next.config.js
const nextConfig = {
  output: 'standalone', // For Docker deployment
  basePath: process.env.NEXT_PUBLIC_BASE_PATH || '',

  images: {
    remotePatterns: [
      {
        protocol: 'http',
        hostname: 'minio',
        port: '9000',
        pathname: '/osint-media/**',
      },
    ],
  },

  poweredByHeader: false, // Security: remove X-Powered-By header
};
```

## Metrics

The frontend exposes no Prometheus endpoint; monitor it through the container healthcheck (`GET /` on port 3000) and Caddy/Loki logs. The admin dashboards read pipeline metrics from the API via `lib/metrics-client.ts` (WebSocket with polling fallback).

## Development

### Local Development

**Prerequisites:**
- Node.js 20+ (the image uses Node 24)
- Running API service at `http://localhost:8000`
- Media: `/media/*` is served by Caddy in production; locally images may be missing

**Setup:**

```bash
cd services/frontend-nextjs

# Install dependencies
npm install

# Create .env.local
cp .env.example .env.local
# Edit .env.local with your API URLs

# Run development server
npm run dev
# Open http://localhost:3000
```

**Available Scripts:**

```bash
npm run dev          # Development server with hot reload
npm run build        # Production build
npm run start        # Start production server
npm run lint         # ESLint
npm run type-check   # TypeScript type checking
npm run test         # Vitest unit tests
```

### Hot Reload

Next.js dev server watches for file changes and automatically:
- Recompiles components
- Refreshes browser (Fast Refresh)
- Preserves component state (where possible)

**React Query Devtools:**

Enabled in development mode:

```typescript
// lib/query-provider.tsx
{process.env.NODE_ENV === 'development' && (
  <ReactQueryDevtools initialIsOpen={false} position="bottom" />
)}
```

Access at bottom of page to inspect query cache, refetch queries, and debug.

### Building for Production

```bash
# Build with default env vars
npm run build

# Build with custom API URL (for Docker)
NEXT_PUBLIC_API_URL=https://api.example.com npm run build
```

**Output:**

```
.next/
├── standalone/          # Self-contained server bundle
│   ├── server.js
│   └── node_modules/
├── static/              # Static assets (JS, CSS)
└── ...
```

## Telegram Embed

`components/TelegramEmbed.tsx` shows the original Telegram post when archived media is missing:

- `needsTelegramEmbed(hasMedia, mediaType, mediaStatus, mediaFailed)`: true when loading failed, when a media post has
  no archived media, or when `mediaStatus` is in `EMBED_STATUSES` (`expired`, `partial`).
- `hideBrokenMedia(onFailed)`: `onError` handler for an archived `<img>` or video `<source>`; hides the element and
  triggers the embed.
- `telegramPostUrl(username, messageId)`: the `t.me` URL. Private channels get a note instead of an embed.

See [Media Storage](../media-storage.md) for the states.

## Troubleshooting

### API Connection Errors

**Problem:** `Failed to fetch from /api/messages`

**Cause:** Using relative URLs instead of `NEXT_PUBLIC_API_URL`.

**Solution:**

```typescript
// ❌ Wrong
const res = await fetch('/api/messages');

// ✅ Correct
const API_URL = process.env.NEXT_PUBLIC_API_URL || 'http://localhost:8000';
const res = await fetch(`${API_URL}/api/messages`);
```

### Hydration Errors

**Problem:** `Text content does not match server-rendered HTML`

**Cause:** Client-rendered content differs from server-rendered HTML (e.g., using `localStorage` without checking `typeof window`).

**Solution:**

```typescript
// ❌ Wrong - SSR will render null, client will render value
const [value, setValue] = useState(localStorage.getItem('key'));

// ✅ Correct - Use useEffect for client-only code
const [value, setValue] = useState(null);
useEffect(() => {
  if (typeof window !== 'undefined') {
    setValue(localStorage.getItem('key'));
  }
}, []);
```

### Media Not Loading

**Problem:** Images/videos show broken icons or the Telegram embed.

**Cause:** the file is not in the buffer or on the box, or `/media/*` is not served (media-gateway down).

**Solution:**

1. Check `docker compose ps media-gateway` and [Media Gateway](../../operator-guide/media-operations.md).
2. Check the post's `media_status` (`expired` and `partial` show the Telegram embed on purpose).
3. A file that fails to load in the browser is hidden by `hideBrokenMedia` and replaced by the embed.

### Build Fails with "Module not found"

**Problem:** `Cannot find module '@/components/...'`

**Cause:** TypeScript path alias not configured.

**Solution:**

Check `tsconfig.json`:

```json
{
  "compilerOptions": {
    "paths": {
      "@/*": ["./*"]
    }
  }
}
```

### Dark Mode Not Working

**Problem:** Theme toggle doesn't change colors.

**Cause:** CSS variables not defined or `next-themes` not configured.

**Solution:**

1. Ensure `ThemeProvider` wraps app in `layout.tsx`
2. Check `globals.css` has `:root` and `.dark` CSS variables
3. Use TailwindCSS classes that reference CSS variables

```typescript
// ✅ Uses CSS variable
className="bg-bg-base text-text-primary"

// ❌ Hard-coded color (won't theme switch)
className="bg-white text-black"
```

### React Query Not Refetching

**Problem:** Data doesn't update when navigating back to page.

**Cause:** Query is cached and `staleTime` hasn't expired.

**Solution:**

```typescript
// Option 1: Reduce staleTime
const { data } = useQuery({
  queryKey: ['messages'],
  queryFn: fetchMessages,
  staleTime: 0, // Always refetch
});

// Option 2: Manual refetch
const { data, refetch } = useQuery(...);
<button onClick={() => refetch()}>Refresh</button>

// Option 3: Invalidate cache
const queryClient = useQueryClient();
queryClient.invalidateQueries({ queryKey: ['messages'] });
```

## Testing

**Unit Tests (Vitest):**

```bash
npm run test              # Run tests
npm run test:run          # Run once (CI)
npm run test:coverage     # Coverage report
```

**Example test:**

```typescript
// components/__tests__/PostCard.test.tsx
import { render, screen } from '@testing-library/react';
import { PostCard } from '@/components/PostCard';

test('renders message content', () => {
  const message = { id: 1, content: 'Test message', /* ... */ };
  render(<PostCard message={message} density="compact" />);

  expect(screen.getByText('Test message')).toBeInTheDocument();
});
```

**Integration Testing:**

Currently no integration tests. Future additions:
- Playwright for E2E testing
- MSW for API mocking
- Storybook for component development

## Related Documentation

- [API Service Documentation](./api.md) - Backend REST API
- [User Guide: Search](../../user-guide/searching.md) - End-user search guide
- [Architecture Overview](../architecture.md) - System architecture
- [Deployment Guide](../../tutorials/deploy-to-production.md) - Docker deployment

## Common Tasks

### Adding a New Route

1. Create file in `app/` directory:

```typescript
// app/new-route/page.tsx
export default function NewRoutePage() {
  return (
    <div>
      <h1>New Route</h1>
    </div>
  );
}
```

2. Add navigation link:

```typescript
// components/HeaderNav.tsx
<Link href="/new-route">New Route</Link>
```

3. Add metadata:

```typescript
export const metadata = {
  title: 'New Route | OSINT Platform',
  description: 'Description for SEO',
};
```

### Adding a New Filter

1. Add state to `SearchFilters.tsx`:

```typescript
const [newFilter, setNewFilter] = useState('');
```

2. Add to `buildFilterUrl`:

```typescript
if (newFilter) params.set('new_filter', newFilter);
```

3. Add UI control:

```typescript
<select
  value={newFilter}
  onChange={(e) => {
    setNewFilter(e.target.value);
    router.push(buildFilterUrl({ newFilter: e.target.value }));
  }}
>
  <option value="">All</option>
  <option value="value1">Value 1</option>
</select>
```

4. Update API client to pass filter to backend.

### Adding a New Component

1. Create component file:

```typescript
// components/NewComponent.tsx
'use client'; // If needs client-side interactivity

interface NewComponentProps {
  data: string;
}

export function NewComponent({ data }: NewComponentProps) {
  return <div>{data}</div>;
}
```

2. Export from index (optional):

```typescript
// components/index.ts
export { NewComponent } from './NewComponent';
```

3. Use in page:

```typescript
import { NewComponent } from '@/components/NewComponent';

<NewComponent data="test" />
```

---

**Last Updated:** 2025-12-09
**Version:** 1.0
**Maintainer:** OSINT Platform Team
