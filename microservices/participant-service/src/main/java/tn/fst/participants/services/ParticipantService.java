package tn.fst.participants.services;
import java.util.List;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;
import org.springframework.http.HttpStatus;
import tn.fst.participants.domain.*;
import tn.fst.participants.api.*;
import tn.fst.participants.persistence.ParticipantRepository;
@Service
@Transactional(readOnly=true)
public class ParticipantService {
 private final ParticipantRepository repository;
 public ParticipantService(ParticipantRepository repository){this.repository=repository;}
 private Participant load(int id){return repository.findById(id).orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND,"Participant not found"));}
 public ParticipantResponse get(int id){return ParticipantResponse.from(load(id));}
 public List<ParticipantResponse> list(boolean includeArchived){return repository.findAll().stream().filter(p->includeArchived||p.active).map(ParticipantResponse::from).toList();}
 public List<ParticipantResponse> batch(List<Integer> ids){
  if(ids.isEmpty()||ids.size()>100)throw new ResponseStatusException(HttpStatus.BAD_REQUEST,"Provide 1-100 participant IDs");
  return repository.findAllById(ids).stream().map(ParticipantResponse::from).toList();
 }
 @Transactional public ParticipantResponse create(ParticipantWriteRequest r){return ParticipantResponse.from(repository.save(new Participant(r.nom().trim(),r.prenom().trim(),r.tache())));}
 @Transactional public ParticipantResponse update(int id,ParticipantWriteRequest r){
  Participant p=load(id);if(!p.active)throw new ResponseStatusException(HttpStatus.CONFLICT,"Archived participant cannot be updated");
  p.nom=r.nom().trim();p.prenom=r.prenom().trim();p.tache=r.tache();return ParticipantResponse.from(p);
 }
 @Transactional public void archive(int id){load(id).active=false;}
}
