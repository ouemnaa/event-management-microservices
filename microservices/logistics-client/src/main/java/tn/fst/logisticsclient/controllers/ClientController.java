package tn.fst.logisticsclient.controllers;

import lombok.RequiredArgsConstructor;
import org.springframework.web.bind.annotation.*;
import tn.fst.logisticsclient.dto.LogisticsDTO;
import tn.fst.logisticsclient.services.LogisticsResilientService;

@RestController
@RequestMapping("/client")
@RequiredArgsConstructor
public class ClientController {
    private final LogisticsResilientService service;
    @GetMapping("/logistics/{id}")
    public LogisticsDTO get(@PathVariable("id") Integer id) { return service.getById(id); }
    @GetMapping("/instance")
    public String instance() { return service.instance(); }
}
