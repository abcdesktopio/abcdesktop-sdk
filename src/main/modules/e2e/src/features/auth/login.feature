@sessions
Feature: Sign in with a reserved account
  The reserved OpenLDAP account comes from the Accounts source CSV, never from this feature.
  Each scenario owns and cleans up its own desktop.

  Background:
    Given the ABCDesktop platform is up

  Scenario: A signed-in user gets a Ready desktop
    When I sign in with my reserved CSV account
    And launching my desktop answers the noVNC connection parameters
    Then my original desktop pod is present in the cluster
    And my desktop is still reachable
