package tn.fst.participants.persistence;
import tn.fst.participants.domain.Participant;
import org.springframework.data.jpa.repository.JpaRepository;
public interface ParticipantRepository extends JpaRepository<Participant,Integer> {}
