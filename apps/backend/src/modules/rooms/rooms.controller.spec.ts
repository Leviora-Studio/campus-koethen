// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import { ApiError } from '../../common/errors/api-error';
import { RoomsController } from './rooms.controller';
import { RoomsService } from './rooms.service';

describe('RoomsController', () => {
  const locale = { requestedLocale: 'de', resolvedLocale: 'de' } as const;

  it('rejects an overlong roomKey without calling the service', async () => {
    const getRoom = jest.fn();
    const controller = new RoomsController({ getRoom } as unknown as RoomsService);

    await expect(controller.detail(locale, 'a'.repeat(121))).rejects.toBeInstanceOf(ApiError);
    expect(getRoom).not.toHaveBeenCalled();
  });
});
