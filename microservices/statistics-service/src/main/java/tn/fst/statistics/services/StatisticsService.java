package tn.fst.statistics.services;
import java.util.*;
import java.util.function.*;
import java.util.stream.*;
import java.time.*;
import java.time.temporal.ChronoUnit;
import java.math.BigDecimal;
import org.springframework.stereotype.Service;
import org.springframework.http.HttpStatus;
import org.springframework.web.server.ResponseStatusException;
import tn.fst.statistics.integration.*;
@Service
public class StatisticsService {
 private final EventsClient events;private final ParticipantsClient participants;private final LogisticsClient logistics;private final FeedbackClient feedback;private final DependencyCalls calls;
 private static final List<String> TASKS=List.of("INVITE","ORGANISATEUR","SERVEUR","ANIMATEUR");
 public StatisticsService(EventsClient events,ParticipantsClient participants,LogisticsClient logistics,FeedbackClient feedback,DependencyCalls calls){this.events=events;this.participants=participants;this.logistics=logistics;this.feedback=feedback;this.calls=calls;}
 private ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_GATEWAY,"Dependency returned missing or invalid statistics data");}
 private List<EventsClient.Snapshot> snapshots(){return calls.get("eventsService",()->{var values=events.snapshots();if(values==null)throw invalid();var seen=new HashSet<Integer>();for(var s:values){if(s==null||s.event()==null||s.event().idEvent()==null||s.event().description()==null||s.event().dateDebut()==null||s.event().dateFin()==null||s.event().dateFin().isBefore(s.event().dateDebut())||s.participantIds()==null||s.logisticsIds()==null||!seen.add(s.event().idEvent()))throw invalid();}return values;});}
 private <T>Map<Integer,T> batch(String name,List<Integer> ids,Function<List<Integer>,List<T>> fetch,Function<T,Integer> key,Consumer<T> validate){
  Map<Integer,T> result=new HashMap<>();for(int i=0;i<ids.size();i+=100){var chunk=ids.subList(i,Math.min(i+100,ids.size()));var values=calls.get(name,()->{var response=fetch.apply(chunk);if(response==null||response.size()!=chunk.size())throw invalid();var map=new HashMap<Integer,T>();for(var value:response){if(value==null)throw invalid();validate.accept(value);Integer id=key.apply(value);if(id==null||!chunk.contains(id)||map.put(id,value)!=null)throw invalid();}return map;});result.putAll(values);}return result;
 }
 private void validParticipant(ParticipantsClient.Participant p){if(p.tache()==null||!TASKS.contains(p.tache())||p.active()==null)throw invalid();}
 private void validResource(LogisticsClient.Resource l){if(l.reserve()==null||l.archived()==null||l.prixUnit()==null||!Float.isFinite(l.prixUnit())||l.prixUnit()<0||l.quantite()==null||l.quantite()<0)throw invalid();}
 private void validFeedback(FeedbackClient.Summary f){if(f.totalFeedbacks()==null||f.totalFeedbacks()<0||f.averageRating()==null||!Double.isFinite(f.averageRating())||f.averageRating()<0||f.averageRating()>5)throw invalid();}
 private Map<String,Long> tasks(Collection<ParticipantsClient.Participant> values){Map<String,Long> result=new LinkedHashMap<>();TASKS.forEach(x->result.put(x,0L));for(var p:values){validParticipant(p);result.put(p.tache(),result.get(p.tache())+1);}return result;}
 private BigDecimal cost(Collection<LogisticsClient.Resource> values){return values.stream().filter(x->x.reserve()&&!x.archived()).map(x->new BigDecimal(x.prixUnit().toString()).multiply(BigDecimal.valueOf(x.quantite()))).reduce(BigDecimal.ZERO,BigDecimal::add);}
 public record EventStats(int idEvent,String description,LocalDate dateDebut,LocalDate dateFin,long dureeJours,int nbParticipants,Map<String,Long> participantsParTache,int nbLogistics,long nbLogisticsReservees,BigDecimal coutLogistiqueReservee,long nbFeedbacks,double averageRating){}
 private List<EventStats> compose(List<EventsClient.Snapshot> selected){
  var participantIds=selected.stream().flatMap(x->x.participantIds().stream()).distinct().toList();var logisticsIds=selected.stream().flatMap(x->x.logisticsIds().stream()).distinct().toList();var eventIds=selected.stream().map(x->x.event().idEvent()).toList();
  var ps=batch("participantService",participantIds,participants::batch,ParticipantsClient.Participant::idPart,this::validParticipant);
  var ls=batch("logisticsService",logisticsIds,logistics::batch,LogisticsClient.Resource::idLog,this::validResource);
  var fs=batch("feedbackService",eventIds,feedback::batch,FeedbackClient.Summary::eventId,this::validFeedback);
  return selected.stream().map(s->{var e=s.event();var p=s.participantIds().stream().map(ps::get).toList();var l=s.logisticsIds().stream().map(ls::get).toList();var f=fs.get(e.idEvent());return new EventStats(e.idEvent(),e.description(),e.dateDebut(),e.dateFin(),ChronoUnit.DAYS.between(e.dateDebut(),e.dateFin())+1,p.size(),tasks(p),l.size(),l.stream().filter(x->x.reserve()&&!x.archived()).count(),cost(l),f.totalFeedbacks(),f.averageRating());}).toList();
 }
 public List<EventStats> list(LocalDate from,LocalDate to,boolean upcoming){
  if((from==null)!=(to==null)||from!=null&&from.isAfter(to))throw new ResponseStatusException(HttpStatus.BAD_REQUEST,"Provide a valid date range");
  LocalDate today=LocalDate.now(ZoneId.of("Africa/Tunis"));return compose(snapshots().stream().filter(s->!upcoming||!s.event().dateDebut().isBefore(today)).filter(s->from==null||!s.event().dateDebut().isBefore(from)&&!s.event().dateDebut().isAfter(to)).toList());
 }
 public EventStats detail(int id){var selected=snapshots().stream().filter(x->x.event().idEvent()==id).toList();if(selected.isEmpty())throw new ResponseStatusException(HttpStatus.NOT_FOUND,"Event not found");return compose(selected).get(0);}
 public record GlobalStats(long nbEvents,long nbEventsAVenir,long nbParticipants,long nbLogistics,long nbLogisticsReservees,double tauxReservation,BigDecimal coutTotalLogistiqueReservee,Map<String,Long> participantsParTache,long nbFeedbacks){}
 public GlobalStats summary(){
  var es=snapshots();var ps=calls.get("participantService",()->{var v=participants.all();if(v==null)throw invalid();v.forEach(this::validParticipant);return v;});
  var ls=calls.get("logisticsService",()->{var v=logistics.all();if(v==null)throw invalid();v.forEach(this::validResource);return v;});
  var fs=batch("feedbackService",es.stream().map(x->x.event().idEvent()).toList(),feedback::batch,FeedbackClient.Summary::eventId,this::validFeedback);
  long reserved=ls.stream().filter(x->x.reserve()&&!x.archived()).count();var today=LocalDate.now(ZoneId.of("Africa/Tunis"));
  return new GlobalStats(es.size(),es.stream().filter(x->!x.event().dateDebut().isBefore(today)).count(),ps.size(),ls.size(),reserved,ls.isEmpty()?0:100.0*reserved/ls.size(),cost(ls),tasks(ps),fs.values().stream().mapToLong(FeedbackClient.Summary::totalFeedbacks).sum());
 }
}
