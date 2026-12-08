package tn.fst.feedback.services;
import java.time.*;
import java.util.List;
import org.springframework.stereotype.Service;
import org.springframework.http.HttpStatus;
import org.springframework.web.server.ResponseStatusException;
import tn.fst.feedback.api.*;
import tn.fst.feedback.integration.*;
@Service
public class FeedbackService {
 private final EventsClient events;private final ParticipantsClient participants;private final DependencyCalls calls;private final FeedbackStore store;
 public FeedbackService(EventsClient events,ParticipantsClient participants,DependencyCalls calls,FeedbackStore store){this.events=events;this.participants=participants;this.calls=calls;this.store=store;}
 private void requireEvent(int id){calls.get("eventsService",()->{var e=events.get(id);if(e==null||e.idEvent()==null||e.idEvent()!=id)throw new ResponseStatusException(HttpStatus.BAD_GATEWAY,"Invalid event response");return e;});}
 public FeedbackResponse submit(FeedbackRequest request){
  var rating=request.note();if(rating==null||!rating.isIntegralNumber()||!rating.canConvertToInt()||rating.intValue()<1||rating.intValue()>5)throw new ResponseStatusException(HttpStatus.BAD_REQUEST,"Rating must be an integer between 1 and 5");
  var eligible=calls.get("eventsService",()->{var value=events.eligibility(request.eventId(),request.participantId());if(value==null||value.event()==null||value.event().idEvent()==null||!value.event().idEvent().equals(request.eventId())||value.registered()==null||value.event().dateFin()==null)throw new ResponseStatusException(HttpStatus.BAD_GATEWAY,"Invalid eligibility response");return value;});
  calls.get("participantService",()->{var p=participants.get(request.participantId());if(p==null||p.idPart()==null||!p.idPart().equals(request.participantId()))throw new ResponseStatusException(HttpStatus.BAD_GATEWAY,"Invalid participant response");return p;});
  if(!eligible.registered())throw new ResponseStatusException(HttpStatus.BAD_REQUEST,"Participant is not registered for this event");
  if(!eligible.event().dateFin().isBefore(LocalDate.now(ZoneId.of("Africa/Tunis"))))throw new ResponseStatusException(HttpStatus.BAD_REQUEST,"Event has not finished");
  return store.create(request.eventId(),request.participantId(),rating.intValue(),request.commentaire(),Instant.now());
 }
 public List<FeedbackResponse> list(int event){requireEvent(event);return store.list(event);}
 public FeedbackStore.Summary summary(int event){requireEvent(event);return store.summaries(List.of(event)).get(0);}
}
