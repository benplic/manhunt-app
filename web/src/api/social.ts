import { apiRequest } from './client'

export async function blockPlayerRemote(playerId: string, token: string): Promise<void> {
  await apiRequest<{ ok: boolean }>('/v1/me/blocks', {
    method: 'POST',
    token,
    body: { player_id: playerId },
  })
}