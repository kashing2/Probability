/** The four-pointed star from the KODE Studio mark. */
export function Star({ className }: { className?: string }) {
  return (
    <svg viewBox="624 438 167.2 173" className={className} aria-hidden fill="currentColor">
      <path d="M707.6 438.5C708.6 480.1 750.5 523.5 790.6 524.5C750.5 525.5 708.6 568.9 707.6 610.5C706.6 568.9 664.7 525.5 624.6 524.5C664.7 523.5 706.6 480.1 707.6 438.5Z" />
    </svg>
  );
}
export function Wordmark() {
  return (
    <span className="flex items-center gap-2 whitespace-nowrap text-[15px] font-semibold tracking-[-0.01em]">
      <Star className="size-4 text-violet" />
      KODE SCOUT
    </span>
  );
}
