/** An error whose message is safe and useful to show to the person who made the request. */
export class AppError extends Error {
  constructor(
    public status: number,
    message: string,
    public details?: unknown
  ) {
    super(message);
  }
}
export const notFound = (what = 'Record') => new AppError(404, `${what} not found.`);
export const badRequest = (m: string, d?: unknown) => new AppError(400, m, d);
export const forbidden = (m = 'Your role does not allow this.') => new AppError(403, m);
