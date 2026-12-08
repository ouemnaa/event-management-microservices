package tn.fst.events.clients;
import org.springframework.stereotype.Component;
import org.springframework.http.HttpStatus;
import org.springframework.web.server.ResponseStatusException;
import tn.fst.events.services.ResilientCalls;
@Component
public class ParticipantDirectory {
 private final ParticipantFeignClient client;private final ResilientCalls calls;
 public ParticipantDirectory(ParticipantFeignClient client,ResilientCalls calls){this.client=client;this.calls=calls;}
 public ParticipantResponse get(int id){return calls.execute(()->{
  ParticipantResponse p=client.get(id);
  if(p==null||p.idPart()==null||p.idPart()!=id||p.nom()==null||p.prenom()==null||p.tache()==null||p.active()==null)
   throw new ResponseStatusException(HttpStatus.BAD_GATEWAY,"Participant returned invalid data");
  return p;
 });}
 public java.util.List<ParticipantResponse> batch(java.util.List<Integer> ids){
  if(ids.isEmpty())return java.util.List.of();
  return calls.execute(()->{
   var values=client.batch(ids);
   if(values==null||values.size()!=ids.size())throw new ResponseStatusException(HttpStatus.BAD_GATEWAY,"Participant batch is incomplete");
   var indexed=new java.util.HashMap<Integer,ParticipantResponse>();
   for(var p:values){
    if(p==null||p.idPart()==null||!ids.contains(p.idPart())||p.nom()==null||p.prenom()==null||p.tache()==null||p.active()==null||indexed.put(p.idPart(),p)!=null)
     throw new ResponseStatusException(HttpStatus.BAD_GATEWAY,"Participant batch is invalid");
   }
   return ids.stream().map(indexed::get).toList();
  });
 }
 public ParticipantResponse requireActive(int id){var p=get(id);if(!p.active())throw new ResponseStatusException(HttpStatus.CONFLICT,"Participant is archived");return p;}
}
