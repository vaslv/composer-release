<?php

declare(strict_types=1);

namespace Vaslv\Release;

use Composer\Command\BaseCommand;
use Symfony\Component\Console\Input\InputInterface;
use Symfony\Component\Console\Input\InputOption;
use Symfony\Component\Console\Output\OutputInterface;

class ReleaseCommand extends BaseCommand
{
    protected function configure(): void
    {
        // `--version` is taken by Composer itself (it prints Composer's version and
        // exits before any command runs), hence `--set-version`.
        $this
            ->setName('release')
            ->setDescription('Pick the next semver version, then tag and optionally push it')
            ->addOption('bump', null, InputOption::VALUE_REQUIRED, 'Bump without asking: patch, minor or major')
            ->addOption('set-version', null, InputOption::VALUE_REQUIRED, 'Release exactly this version (X.Y.Z, no prefix)')
            ->addOption('push', null, InputOption::VALUE_NONE, 'Push the branch and the tag without asking')
            ->addOption('no-push', null, InputOption::VALUE_NONE, 'Do not push and do not ask')
            ->addOption('yes', 'y', InputOption::VALUE_NONE, 'Answer yes to "Proceed?" and to the not-main branch question')
            ->addOption('allow-container-push', null, InputOption::VALUE_NONE, 'Allow pushing from inside a container');
    }

    protected function execute(InputInterface $input, OutputInterface $output): int
    {
        $script = \dirname(__DIR__) . '/bin/release';

        if (!is_file($script)) {
            $output->writeln(sprintf('<error>Release script not found: %s</error>', $script));

            return 1;
        }

        $command = 'bash ' . escapeshellarg($script);
        foreach (self::scriptArguments($input) as $argument) {
            $command .= ' ' . escapeshellarg($argument);
        }

        // passthru() shares the terminal with the script, keeping its prompts interactive.
        // Pre-set the exit code: passthru() leaves it untouched when the process fails to launch.
        $exitCode = 1;
        passthru($command, $exitCode);

        return $exitCode;
    }

    /**
     * Translates the command's options into bin/release arguments.
     *
     * @internal
     *
     * @return list<string>
     */
    public static function scriptArguments(InputInterface $input): array
    {
        $arguments = [];

        foreach (['bump', 'set-version'] as $name) {
            $value = $input->getOption($name);
            if (\is_string($value) && $value !== '') {
                $arguments[] = sprintf('--%s=%s', $name, $value);
            }
        }

        foreach (['push', 'no-push', 'yes', 'allow-container-push'] as $name) {
            if ($input->getOption($name) === true) {
                $arguments[] = '--' . $name;
            }
        }

        // Composer's global -n, or Composer's own verdict that there is no terminal.
        if (!$input->isInteractive()) {
            $arguments[] = '--no-interaction';
        }

        return $arguments;
    }
}
