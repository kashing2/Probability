/** All configuration is read here, on the server. Nothing in this file may reach the browser. */
const get = (k: string) => process.env[k]?.trim() || undefined;

export const env = {
  get databaseUrl() {
    const v = get('DATABASE_URL');
    if (!v) throw new Error('DATABASE_URL is not set. Copy .env.example to .env.');
    return v;
  },
  get appUrl() {
    return get('APP_URL') ?? 'http://localhost:3000';
  },
  get allowSignup() {
    return get('ALLOW_SIGNUP') === 'true';
  },
  get storageDir() {
    return get('STORAGE_DIR') ?? './var/storage';
  },
  get googlePlacesKey() {
    return get('GOOGLE_PLACES_API_KEY');
  },
  get googleDailyLimit() {
    return Number(get('GOOGLE_PLACES_DAILY_LIMIT')) || 100;
  },
  get overpassUrl() {
    return get('OVERPASS_URL');
  },
  get mapStyleUrl() {
    return get('MAP_STYLE_URL');
  },
  get factoryUrl() {
    return get('KODE_FACTORY_URL');
  },
  get factorySecret() {
    return get('KODE_FACTORY_SECRET');
  },
  get ai() {
    const provider = get('AI_PROVIDER');
    const key = get('AI_API_KEY');
    if (!provider || !key) return null;
    return {
      provider,
      key,
      model: get('AI_MODEL'),
      baseUrl: get('AI_BASE_URL'),
      priceIn: Number(get('AI_PRICE_INPUT_PER_MTOK')) || undefined,
      priceOut: Number(get('AI_PRICE_OUTPUT_PER_MTOK')) || undefined
    };
  }
};
