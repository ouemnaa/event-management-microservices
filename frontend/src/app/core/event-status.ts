/** Backend business dates are calendar dates in Africa/Tunis, not browser UTC. */
export function businessToday(): string {
  const parts = new Intl.DateTimeFormat('en', { timeZone: 'Africa/Tunis', year: 'numeric', month: '2-digit', day: '2-digit' }).formatToParts(new Date());
  const value = (type: string) => parts.find(p => p.type === type)!.value;
  return `${value('year')}-${value('month')}-${value('day')}`;
}
export function eventStatus(event: { dateDebut: string; dateFin: string }, today = businessToday()): 'Upcoming' | 'Ongoing' | 'Completed' {
  return event.dateFin < today ? 'Completed' : event.dateDebut >= today ? 'Upcoming' : 'Ongoing';
}
