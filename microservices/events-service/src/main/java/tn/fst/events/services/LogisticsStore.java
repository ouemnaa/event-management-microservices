package tn.fst.events.services;
import java.util.List;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.http.HttpStatus;
import org.springframework.web.server.ResponseStatusException;
import tn.fst.events.domain.LogisticsLink;
import tn.fst.events.persistence.*;
@Service @Transactional(readOnly=true)
public class LogisticsStore {
 private final EventRepository events;private final LogisticsLinkRepository links;
 public LogisticsStore(EventRepository events,LogisticsLinkRepository links){this.events=events;this.links=links;}
 private void lock(int id){events.lock(id).orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND,"Event not found"));}
 @Transactional public void add(int id,int resourceId){lock(id);if(links.existsByLogisticsId(resourceId))throw new ResponseStatusException(HttpStatus.CONFLICT,"Resource already assigned to an event");links.saveAndFlush(new LogisticsLink(id,resourceId));}
 @Transactional public void remove(int id,int resourceId){lock(id);if(links.deleteByEventIdAndLogisticsId(id,resourceId)==0)throw new ResponseStatusException(HttpStatus.NOT_FOUND,"Logistics association not found");}
 public List<Integer> ids(int id){if(!events.existsById(id))throw new ResponseStatusException(HttpStatus.NOT_FOUND,"Event not found");return links.findByEventId(id).stream().map(x->x.logisticsId).toList();}
}
