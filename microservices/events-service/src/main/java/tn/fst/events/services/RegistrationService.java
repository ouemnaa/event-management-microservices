package tn.fst.events.services;
import java.util.List;
import org.springframework.stereotype.Service;
import tn.fst.events.clients.*;
@Service
public class RegistrationService {
 private final RegistrationStore store;private final ParticipantDirectory directory;
 public RegistrationService(RegistrationStore store,ParticipantDirectory directory){this.store=store;this.directory=directory;}
 // Network validation is outside the local database transaction.
 public void register(int eventId,int participantId){store.assertEvent(eventId);directory.requireActive(participantId);store.add(eventId,participantId);}
 public List<ParticipantResponse> participants(int eventId,int page,int size){return directory.batch(store.ids(eventId,page,size));}
}
