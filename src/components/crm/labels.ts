import { Camera, CheckSquare, GitCommitHorizontal, Mail, MapPin, MessageCircle, MessageSquareText, NotebookPen, Phone, Share2, Users, type LucideIcon } from 'lucide-react';

export const KIND: Record<string, { label: string; icon: LucideIcon; past: { out: string; in: string } }> = {
  note: { label: 'Note', icon: NotebookPen, past: { out: 'Note', in: 'Note' } },
  call: { label: 'Call', icon: Phone, past: { out: 'Called', in: 'They called' } },
  whatsapp: { label: 'WhatsApp', icon: MessageCircle, past: { out: 'WhatsApp message sent', in: 'WhatsApp reply' } },
  email: { label: 'Email', icon: Mail, past: { out: 'Email sent', in: 'Email reply' } },
  instagram: { label: 'Instagram', icon: Camera, past: { out: 'Instagram message sent', in: 'Instagram reply' } },
  facebook: { label: 'Facebook', icon: Share2, past: { out: 'Facebook message sent', in: 'Facebook reply' } },
  meeting: { label: 'Meeting', icon: Users, past: { out: 'Meeting', in: 'Meeting' } },
  visit: { label: 'Visit', icon: MapPin, past: { out: 'Visited', in: 'They visited' } },
  task: { label: 'Task', icon: CheckSquare, past: { out: 'Task', in: 'Task' } },
  stage: { label: 'Stage', icon: GitCommitHorizontal, past: { out: 'Stage', in: 'Stage' } },
  system: { label: 'System', icon: MessageSquareText, past: { out: 'System', in: 'System' } }
};
export const kindOf = (k: string) => KIND[k] ?? KIND.system!;

/** "Spoke to them", "They replied" and "Meeting held" count as an answer in the daily suggestions. */
export const OUTCOMES: Record<string, string[]> = {
  call: ['Spoke to them', 'No answer', 'Left a message', 'Wrong number', 'Asked to call back', 'Not interested'],
  whatsapp: ['Sent', 'They replied', 'Not on WhatsApp', 'Not interested'],
  email: ['Sent', 'They replied', 'Bounced', 'Not interested'],
  instagram: ['Sent', 'They replied', 'Not interested'],
  facebook: ['Sent', 'They replied', 'Not interested'],
  meeting: ['Meeting held', 'They cancelled', 'Did not show up', 'Moved to another date'],
  visit: ['Spoke to them', 'Left our card', 'Closed', 'Not interested'],
  task: []
};
export const REPLIES = ['Wants more information', 'Asked for a price', 'Asked for a meeting', 'Not interested', 'Asked not to be contacted'];

const SOURCES: Record<string, string> = { manual: 'Added by hand', csv: 'Imported file', overture: 'Overture Maps', google_places: 'Google Places', osm: 'OpenStreetMap', overpass: 'OpenStreetMap', website: 'Website', sample: 'Sample data' };
export const sourceLabel = (s: string) => SOURCES[s] ?? s.replace(/_/g, ' ').replace(/^./, (c) => c.toUpperCase());
