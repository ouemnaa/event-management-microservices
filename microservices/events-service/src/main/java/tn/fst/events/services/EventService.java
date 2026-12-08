package tn.fst.events.services;
import java.time.*;
import java.util.List;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.http.HttpStatus;
import org.springframework.web.server.ResponseStatusException;
import tn.fst.events.domain.Event;
import tn.fst.events.api.*;
import tn.fst.events.persistence.EventRepository;
@Service
@Transactional(readOnly=true)
public class EventService {
 private final EventRepository repository;
 public EventService(EventRepository repository){this.repository=repository;}
 public Event load(int id){return repository.findById(id).orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND,"Event not found"));}
 public EventResponse get(int id){return EventResponse.from(load(id));}
 private void validate(EventWriteRequest r){if(r.dateFin().isBefore(r.dateDebut()))throw new ResponseStatusException(HttpStatus.BAD_REQUEST,"End date must not precede start date");}
 @Transactional public EventResponse create(EventWriteRequest r){validate(r);return EventResponse.from(repository.save(new Event(r.description().trim(),r.dateDebut(),r.dateFin(),r.cout())));}
 @Transactional public EventResponse update(int id,EventWriteRequest r){
  validate(r);Event e=repository.lock(id).orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND,"Event not found"));
  e.description=r.description().trim();e.dateDebut=r.dateDebut();e.dateFin=r.dateFin();e.cout=r.cout();return EventResponse.from(e);
 }
 public List<EventResponse> list(LocalDate from,LocalDate to){
  if((from==null)!=(to==null)||from!=null&&from.isAfter(to))throw new ResponseStatusException(HttpStatus.BAD_REQUEST,"Provide a valid startFrom/startTo pair");
  return (from==null?repository.findAllByOrderByDateDebutAscIdEventAsc():repository.findByDateDebutBetweenOrderByDateDebutAscIdEventAsc(from,to)).stream().map(EventResponse::from).toList();
 }
 public List<EventResponse> upcoming(){return repository.findByDateDebutGreaterThanEqualOrderByDateDebutAscIdEventAsc(LocalDate.now(ZoneId.of("Africa/Tunis"))).stream().map(EventResponse::from).toList();}
}
