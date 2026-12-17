import assert from 'node:assert/strict';
import { createHash, randomBytes } from 'node:crypto';
import test from 'node:test';
import jwt from 'jsonwebtoken';
import mongoose from 'mongoose';
import { PAYMENT_STATUSES } from './payments.js';
import { createChatifyModels } from './models.js';

test('creates core models with the expected query and safety indexes', () => {
  const isolatedMongoose = new mongoose.Mongoose();
  const models = createChatifyModels({
    mongoose: isolatedMongoose,
    PAYMENT_STATUSES,
    createPlatformFeeCollector: () => ({}),
    createAuthMiddleware: () => () => {},
    createHash,
    randomBytes,
    jwt,
    env: { jwt: 'unit-test-secret', jwtExpiresIn: '1h' },
  });

  assert.equal(models.User.modelName, 'User');
  assert.equal(models.Message.modelName, 'Message');
  assert.equal(models.Payment.modelName, 'Payment');
  assert.equal(models.RevokedSession.modelName, 'RevokedSession');
  assert.ok(
    models.Message.schema.indexes().some(([, options]) =>
      options?.name === 'conversation_history_cursor_v1',
    ),
  );
  assert.ok(
    models.Payment.schema.indexes().some(([, options]) =>
      options?.name === 'workspace_billing_pending_unique_v1',
    ),
  );
  assert.ok(
    models.RevokedSession.schema.indexes().some(([, options]) =>
      options?.name === 'revoked_session_expiry_v1',
    ),
  );
  assert.equal(typeof models.auth, 'function');
});
