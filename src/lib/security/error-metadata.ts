export function safeErrorMetadata(error: unknown): {
  errorType: string;
  code?: string;
} {
  const errorType = error instanceof Error ? error.name : "UnknownError";
  if (
    typeof error === "object" &&
    error !== null &&
    "code" in error &&
    typeof error.code === "string"
  ) {
    return { errorType, code: error.code };
  }
  return { errorType };
}
